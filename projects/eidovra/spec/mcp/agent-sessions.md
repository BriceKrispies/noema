# Agent sessions, branches, concurrency and audit

Owner: MCP. Index: [index.md](index.md). Decisions: [ADR-0802](../decisions/ADR-0802.md) (identity, replica and
experimental branch per session), [ADR-0803](../decisions/ADR-0803.md) (fast-forward promotion only; its checkout
composition is superseded in part by rulings R4.2 and by [ADR-0818](../decisions/ADR-0818.md), which sets the
actor-bound branch rule and the bootstrap authority used here; the principal's record of the partial supersession is item 2 of [ADR-0093](../decisions/ADR-0093.md)), [ADR-0809](../decisions/ADR-0809.md) (bootstrap actor; sessions cannot open
sessions), [ADR-0810](../decisions/ADR-0810.md) (host-owned audit log; CommandId allocation at submission),
[ADR-0813](../decisions/ADR-0813.md) (commit order of session state and audit), [ADR-0814](../decisions/ADR-0814.md) (naming).
Binding: ARCH state-model §2 (`SessionState::agent_sessions`, rule S8), commands.md §3 (ActorId, CommandId),
transition.md §2.1 (check 4, the replay guard), ADR-0201 (replicas), ADR-0102 (single writer), contracts §3 and §6.2,
and [rulings-r1](../architecture/rulings-r1.md) R2.2, R2.3, R4.2 and R1.1.

An agent session is the unit of identity for an AI agent working through MCP. Several agent sessions work at the
same time on one host. Each has its own actor, its own replica, and its own experimental branch, so its edits are
isolated until a promotion.

## 1. Model

```
host process
  ├ host actor "host"              trust Host (SEC §3); issues permission.grant for the bootstrap actor
  ├ bootstrap connection actor "bootstrap" trust none (SEC §3.1); its only command is agent.open, under rule G8b
  ├ runtime (one AppState, one inbox: ADR-0102)
  │    ├ human session   actor "user"              branch bound to each document for actor "user" (R4.2, UI)
  │    ├ agent session A actor "agent-<24 hex>"    replica R_A  branch "agent/<label>-<hash8>"
  │    └ agent session B actor "agent-<24 hex>"    replica R_B  branch "agent/<label>-<hash8>"
  └ host-owned audit logs (one per agent session; memory of the host process, not AppState; §6)
```

Every write from any session enters the same runtime inbox and is applied one at a time (R1). Sessions interleave at
command granularity and never race inside a command. Agent sessions cannot open other agent sessions (§3.1).

**Browser-hosted projects.** For a browser project the host holds no `ProjectState` and applies no project command
itself (hosting.md R-2). It holds the `SessionState` of agent sessions, grants and audit logs, so agent sessions
live in the host, not in the browser. The document-targeting envelopes of §5.1 and the fast-forward of §7.2 are relayed
to the browser runtime, which is the authority for the branches. The branch head needed by §5.2 is read through the
bridge with `qry:branch.list` (PER).

## 2. Identity

### 2.1 ActorId and ReplicaId

| Value | Rule |
|---|---|
| `ActorId` of an agent session | `"agent-" + lowercase hex of the first 12 bytes of the TokenRecord key (§2.2)` (24 hex characters; 30 bytes in total; matches commands.md §3, `[a-z0-9][a-z0-9._-]{0,63}`). Derived, so the same token gives the same ActorId and no agent chooses another's. |
| `ActorId` of the bootstrap | `"bootstrap"`, the reserved name of security/capabilities.md §3.1 (trust none). One per host process; its CommandIds come from the host counter of §5.4 keyed by this actor. It has no ReplicaId of its own: the envelope carries the new session's replica. |
| `ReplicaId` of an agent session | Random value in `1 ..= 2^63 - 1` from OS entropy by the host (ADR-0201). Redrawn if it is already a key of `ProjectState::id_counters`, of an open session, or of a retained session. |
| Human session | ActorId `user`, the installation's ReplicaId (boundary, ADR-0201). |

### 2.2 Session token

| Property | Rule |
|---|---|
| Format | `ags_` followed by 52 Crockford base32 characters encoding 32 bytes from OS entropy (`^ags_[0-9A-HJKMNP-TV-Z]{52}$`). |
| Issue | Returned once, in the tool result of `agent_open`, in the field `token`, outside `AgentOpenResult`. Never logged, never placed in a command payload, never in a resource, never a tool argument. |
| Storage | The host keeps one SEC `TokenRecord` per token (host-hardening.md §2.1), keyed by `hash = blake3::derive_key("eidovra.token.v1", the 32 raw bytes)` (security.md §4.2). The agent session refers to that record by its key and stores no token digest of its own. |
| Carriage | Streamable HTTP: the token is sent only in the `Authorization: Bearer` header of each request (host-hardening.md T7). Stdio has no header: the connection is bound to the session its own `agent_open` opened (§2.4). |
| Check | Header token → decode to 32 raw bytes → derive-key digest under `eidovra.token.v1` → lookup of the `TokenRecord` (T2, T8). The record's actor is the request's actor. The lookup is by map key; no comparison of raw tokens is performed. A token found in a URL, query string, cookie, tool argument or body is ignored (T7). |
| Lifetime | Until `agent.close`, host shutdown, or idle expiry (§3.3). |

The audit entry stores `args_digest` of the canonical arguments; the token is not an argument, so it is never in that digest, and it is never stored in clear.

### 2.4 Stdio connection binding

A stdio connection has no HTTP header, and it has no token argument (§2.2). It is bound to at most one agent session: the one its own `agent_open` opened. The host keeps that binding as connection state, outside `AppState`, and removes it when the session closes (by `agent_close`, idle expiry or host shutdown). After the binding is removed the connection holds no authority: it is not returned to the bootstrap actor, it cannot call `agent_open` again, and the host marks it closed for the rest of the process (security/host-hardening.md T10). The next tool call on it, `agent_open` included, is refused with `err:agent.session_required` and changes nothing; AC-MCP-042.3 tests this with zero exceptions. A new `agent_open` needs a new stdio connection (a new process). Before any `agent_open` on the connection, the connection holds only the bootstrap actor's authority (security.md §1). The token in the `agent_open` result is then not needed on that connection, and it is still returned so that the same agent can reconnect over Streamable HTTP.

### 2.3 Host-filled fields

`agent.open` carries these host-filled fields (tool-generation.md §3.3): `profile` and `scope`, copied from the
connection policy entry (security.md §3.4), `token_record`, `replica` and `branch_name`. The host computes them before
the envelope is built. The agent sends `label`, `document` and `base_branch` only. `branch_name` is
`"agent/" + label + "-" + hex(token_record[0..4])` (eight hexadecimal characters).

## 3. Lifecycle

### 3.1 Open

`agent_open` is the only tool callable without an agent session (security.md §1). Its envelope is a single command, not a
transaction: actor `bootstrap`, a CommandId from the bootstrap counter of §5.4, the new session's replica, and
`cmd:agent.open` as its only command. `agent.open` creates the branch `branch_name` from `base_branch` (a PER ref change
with no revision) in the same transition as the session, so the branch and the session exist or neither does, and the
transition is authorized by rule G8b alone, which the `bootstrap` connection holds (security/grants.md §2). It also installs
the binding of the new session actor for `document` to `branch_name` (§5.1). An `agent_open` whose request carries an agent
session token (an `Authorization` header of an agent session, or a bound stdio session) is refused (REQ-MCP-042).

### 3.2 Close

`agent.close` sets `status = Closed` and records `closed_reason`. The branch is kept; the agent layer never deletes a
branch. Deleting a branch is a PER command with its own rules (`branch.delete`, destructive, §3 of security.md).
Closing removes the session's `Write` grants with the session (the grants are part of the session record).

### 3.3 Idle expiry

The host runs a sweep every 60 seconds of its monotonic clock. For each open session whose last call (or its
`agent_open`) is more than 4 hours (14 400 seconds) before the sweep, the host submits `agent.close { session, reason:
IdleTimeout }` as the `host` actor (§8, rule C-H). The core never decides expiry from a clock value (contracts
§8). A call that arrives after closing fails with `err:agent.session_closed`. The sweep is the only expiry path, so a
session that is never called again is closed within one sweep period after its 4 hours.

### 3.4 Limits and retention

| Quantity | Limit |
|---|---|
| Open agent sessions per host | 64 (`err:agent.session_limit`, `limit = 64`) |
| Session records in `SessionState.agent_sessions` (open and retained closed together; `AGENT_SESSIONS_MAX`, ARCH state-model §2) | 64. An `agent.open` on a map of 64 records first removes the closed record with the smallest `opened_at` (ties: smallest ActorId) and calls `evict_actor` (ARCH state-model §2.5) for that record's actor. When all 64 records are open, the open is refused with `err:agent.session_limit` |
| Calls in flight per session | 8 (protocol.md §11) |
| Audit entries per session (host log) | 4096. When full, the oldest entry is dropped and `audit_dropped` is incremented |
| Host shutdown | Every open session is closed with `HostShutdown` (hosting.md §2.3) |

### REQ-MCP-038 — Idle sessions are closed by the sweep and retention is bounded
- **Statement:** The host sweep of §3.3 closes every open session idle for more than 4 hours, so that the 64-session limit cannot be held by abandoned sessions, and the state keeps at most 64 session records, open and closed together (§3.4).
- **Priority:** must

#### AC-MCP-038.1 — Abandoned sessions do not block opening
- **Criterion:** With 64 open sessions whose last call is 4 hours and 1 second old on the injected monotonic clock, the next sweep closes all 64 with `IdleTimeout`, and a following `agent_open` succeeds. The sweep runs within 60 seconds of the injected clock. Zero deviations over 20 trials.
- **Verification:** integration (TEST-MCP-038)
- **Class:** exact

```test
kind := integration.
given := [open_sessions(64, idle_seconds(14401)), injected_monotonic_clock, trials(20)].
do := [sweep(), cmd:agent.open()].
expect := [closed_by_sweep == 64, close_reason == IdleTimeout(), agent_open_result == Ok(), sweep_seconds =< 60].
```

#### AC-MCP-038.2 — Retention bound
- **Criterion:** After 2000 open-and-close cycles on one host process (each cycle opens a session, applies one successful command as the session's actor, and closes it), the state holds exactly 64 session records (all closed), and the 1936 removed records are the ones with the smallest `opened_at` (ties by smallest ActorId). The number of cycles exceeds ACTORS_MAX = 1024 and no `agent.open` returns `err:app.actor_limit`: `last_command_per_actor` holds at most 66 entries (the 64 retained session actors, `user` and `bootstrap`), and no entry exists for the actor of any removed record. Exact over 10 runs.
- **Verification:** unit (TEST-MCP-058)
- **Class:** exact

```formal
statement := all(R, mcp.cycle_run,
        holds(cycles(R) == 2000 and cycles(R) > limit.actors_max
            and array.len(session_records(final_state(R))) == 64
            and array.all(session_records(final_state(R)), S => closed(S))
            and array.len(removed_records(R)) == 1936
            and array.all(removed_records(R), X => array.all(session_records(final_state(R)),
                S => opened_at(X) < opened_at(S) or (opened_at(X) == opened_at(S) and actor(X) < actor(S))))
            and array.all(agent_open_results(R), Q => Q \== Err("app.actor_limit"))
            and array.len(mcp.recorded_actors(final_state(R))) =< 66
            and array.all(removed_records(R), X => (\+ array.any(mcp.recorded_actors(final_state(R)), A => A == actor(X)))))).
evidence := sampled(gen.CycleRun, 10).
```

#### AC-MCP-038.3 — Host and agent close paths name the session
- **Criterion:** For 100 idle expiries and 100 host shutdowns, each `agent.close` envelope has actor `host`, its payload names the closed session, and that session's grants and binding are removed in the same transition. For 100 `agent_close` calls by an agent session naming another session in `session`, each is refused with `err:agent.invalid_arguments` (`field = "session"`) and no state changes. Zero violations.
- **Verification:** integration (TEST-MCP-038)
- **Class:** exact

```test
kind := integration.
given := [host_idle_expiries(100), host_shutdowns(100), agent_close_naming_other_session(100)].
do := [expire_idle_sessions(), shut_down_host(), cmd:agent.close(other_session)].
expect := [close_envelope_actor == host, close_payload_names_closed_session == true, grants_and_binding_removed_in_same_transition == true, refusal == Err("agent.invalid_arguments"), refusal_field == "session", state_changes == 0].
```

## 4. Capabilities

The session's `granted` set is the capability set of the policy profile named by `profile` (SEC §9, security.md §3.2),
installed at the session `scope` (`type:ScopeArg`, SEC). The bootstrap actor may name a profile only, never explicit
capabilities (grants.md G8b), so the payload carries no capability list and the result has no `not_granted` list.
The agent does not choose `profile` or `scope`; the host copies them from the connection's policy entry. Grants are
installed as described in security.md §3.1.

The profile `trusted` (ADR-1168; capabilities.md §9) is opt-in. It is granted per session only, by a Host or Human
act on that session: `permission.apply_profile` (grants.md G12), at the session's opening or later. The saved connection
policy entry `mcp.agent_profile` may not name it; the host-config validation refuses that value by name (security.md §3.4). No agent can name it for itself (grants.md G2(a)). A session of
`trusted` holds `destructive.confirm` and `history.rewrite` at its `scope` in addition to the `author` set, and its destructive
and history-rewriting calls are audited as `TrustedCall` (audit-and-secrets.md rule C8). A tool is listed for the session only when all of its required capabilities
are granted (security.md §2).

## 5. Branches, checkout, preconditions and command identifiers

### 5.1 Branch binding per actor

The binding is set once, by `agent.open` (§8, step 6), and removed by `agent.close`. No agent sends `branch.checkout`, and no
other command changes the binding. `promote` composes `cmd:branch.fast_forward` (§7.2).

Rulings-r1 R4.2 replaces the checkout of earlier drafts. The session state maps `(actor, document)` to the active
branch (`SessionState.branch_bindings: OrdMap<BranchBindingKey, BranchId>`, ARCH state-model §2), and the envelope's
actor selects that branch. Consequently:

- `agent.open` installs the binding of the session actor for `document` to `branch_name`; `agent.close` removes it. The
  branch itself is kept (§3.2).
- **Isolation rules.** (1) Every document-targeting command of a session is applied to the branch bound to its actor. (2) No session sends `branch.checkout` or opens another session (REQ-MCP-042). (3) A library command from an agent envelope is authorized like any command (persistence/library-scope.md, REQ-PER-118; AC-MCP-027.3): a library entry is project scope, so it is written to the `project` branch, never to the agent's branch, and is visible to every actor at its next command; it is one undo step on the agent session's project stack (history-undo.md §2.1).
- A document-targeting envelope of an agent session carries the command only. No `branch.checkout` is added and no
  transaction wrapper is built. `txn_execute` submits one flat list of its commands (generic-tools.md §2), so
  agent-sessions never nest or reorder transactions (ADR-0101).
- The human session is the actor `user`. It has its own binding per document (installed by the UI on the user branch),
  so its commands and its history commands (`history.undo`, `history.redo`, `history.goto`) act on the user branch's
  undo stack (PER H4) regardless of what any agent session has bound. No wrapping is needed.
- PER records one revision for each applied top-level command on the branch bound to the envelope's actor, so an agent's
  revisions carry the agent branch and never the user branch (CI-MCP-02 is answered by R4.2; PER confirms the revision
  attribution in persistence/_interfaces.md).
- The native UI shows agent-session branches from `qry:agent.sessions` (§10). The earlier "agent branch checked out"
  indicator and the checkout offer are withdrawn with the checkout (UI owns the panel).

### 5.2 Revision preconditions

A command may carry `precondition: {"document": D, "revision": R}` (tool-generation.md §3.2). The host evaluates it in
two steps:

1. Read the head of the session's branch with `qry:branch.list` (PER) from the state of the current turn, or through
   the bridge for browser projects, before the envelope is built.
2. If the head differs from `R`, reject with `err:app.precondition_failed` (`expected = R`, `actual = head`) without
   building the envelope. Otherwise build the envelope with `Precondition::DocumentHead { document, revision = R }`,
   which ARCH checks inside the turn against the branch bound to the envelope's actor (§5.1). The check is consistent
   because the turn is atomic.

The host adds `details.hint = "query branch.list then resubmit"`.

### 5.3 Conflict detection

| Point | Detection | Code |
|---|---|---|
| Stale read by an agent | §5.2 precondition | `app.precondition_failed` |
| Edit conflict inside one branch (an EDIT override diverged from its base after regeneration) | EDIT's `Conflict` records | EDIT's `conflict.*` codes |
| Promotion of a diverged branch | PER's fast-forward check | `branch.not_fast_forward`, `branch.head_moved` |

### 5.4 Command identifiers and retries

**Allocation (REQ-MCP-040).** Each agent session (and the bootstrap actor) has a host-held counter `next_id`, starting at
1 at open and never decremented. Allocating an identifier, building the envelope and enqueueing it to the runtime inbox
happen under one per-session submit lock, in that order. Consequently the inbox order of a session's envelopes is the
allocation order, and the ARCH replay guard (transition.md §2.1 check 4: `id > last_command_per_actor[actor]`) accepts
every envelope in that order. A rejected envelope does not change `last_command_per_actor`, and a later identifier
remains greater than it. An actor whose record `agent.open` evicted (§8 step 4) has no entry in `last_command_per_actor`, so its first envelope after a return has no check 4 and starts a new replay window; the host counter `next_id` of that actor is not reset, so the identifiers of the new window keep increasing. An envelope of a closed session is refused by `authorize` before check 4 (ARCH state-model §2.5), so eviction never lets a stale envelope apply. Dry runs allocate identifiers too, which is harmless because a dry run changes no state.

**Retries (REQ-MCP-040).** A state-changing call whose outcome is unknown (bridge closed, cancellation, host
timeout) must not be resubmitted without a document precondition. Its retry carries `precondition: {document,
revision}` with the head read before the first attempt (§5.2). If the first attempt applied, the head moved, so the retry
fails with `err:app.precondition_failed` and changes nothing. A state-changing call without a document precondition is
not retried by the host; the client reads the state and decides (protocol.md §6.3).

## 6. Audit

### 6.1 Where the audit lives

The audit log of an agent session is held by the host process, outside `AppState`. The destructive and history-rewriting
calls of a session of the `trusted` profile are also written to the persisted security audit chain as `TrustedCall`
(audit-and-secrets.md rule C8, ADR-1168). Queries, rejected calls and dry runs
are audited without a command, so the audit is not a state change (contracts §4: a query never changes state). The
host writes the log entries itself; there is no audit-append command (ADR-0810; no command of that name is defined,
and SEC's `host.audit` capability belongs to the host's own writes). The log is memory of the host and
is not restored across host restarts (§12). Durable evidence of applied commands is the revision history of PER, whose
revision records carry the actor, replica, issued time and canonical command bytes (PER `Revision`).

**Commit order (rulings R2.4, ADR-0813).** When a call changes session state (`agent.open`, `agent.close`, and the
binding changes of §5.1), the new session state is committed only after the security audit record of that call is
appended to the host log. A failed append refuses the call with no state change.

### 6.2 Entries

Each tool call that reaches decoding with a valid agent session produces entries as follows:

1. Before the envelope is submitted, one entry with outcome `Pending` is appended. Its `seq` is the next value.
2. After the outcome is known and before the response is written, the same entry is updated to its final outcome.

A `Pending` entry never survives a response. A process that is killed loses its logs with the sessions (§12); the
revision history keeps every applied command.

### type:AuditEntry

- **Owner:** MCP

```rust
#[derive(Serialize, Deserialize, JsonSchema, Clone, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct AuditEntry {
    pub seq: u64,                    // host-assigned: last + 1, starts at 1, never reused
    pub at: Timestamp,               // host clock at decode (metadata)
    pub tool: String,                // tool name as called, e.g. "layer_create"
    pub command: Option<String>,     // "layer.create" for command tools; None for queries and generic tools
    pub command_id: Option<CommandId>,
    pub request_id: String,          // JSON-RPC id text, at most 64 bytes
    pub outcome: AuditOutcome,
    pub args_digest: ContentHash,    // BLAKE3 (plain) of the canonical JSON arguments
}
```

### type:AuditOutcome

- **Owner:** MCP

```rust
pub enum AuditOutcome {
    Pending,                         // transient, §6.2 step 1
    Applied,                         // Execute, state changed or no change
    DryRun,
    Queried,
    Rejected { code: ErrorCode },    // the code returned to the client
    Cancelled,
}
```

The ring is `AgentAuditLog::entries: VecDeque<AuditEntry>` in the host, with capacity 4096. When full the oldest entry
is removed and `audit_dropped` is incremented. `seq` values are never reused.

### REQ-MCP-025 — Every agent call is audited exactly once
- **Statement:** For every tool call that reaches decoding with a valid session, exactly one entry is appended to that session's audit log before the response is written, its final outcome is set per §6.2 before the response, and no token or raw argument value appears in the entry.
- **Priority:** must

#### AC-MCP-025.1 — One entry per call, no secrets
- **Criterion:** Over 1000 mixed calls (applied, dry run, query, rejected, cancelled), the audit log gains exactly 1000 entries in `seq` order, no entry is `Pending` when its response is read, each `outcome` is correct for its call, and a scan of the entries for the token text and the token digest hex finds zero matches. Zero violations.
- **Verification:** integration (TEST-MCP-025)
- **Class:** exact

```test
kind := integration.
given := [mixed_calls(1000, [applied, dry_run, query, rejected, cancelled]), empty_audit_log].
do := [run_calls()].
expect := [array.len(qry:agent.audit(session)) == 1000, entries_in_seq_order == true, no_entry_pending_at_response == true, outcome_correct_per_call == true, token_text_matches == 0, token_digest_hex_matches == 0].
```

#### AC-MCP-025.3 — Commit order of session state and audit (rulings R2.4)
- **Criterion:** For 200 `agent.open` and `agent.close` calls, with the audit append made to fail by injection on a random 50 % of calls, the session map and the bindings of §5.1 change exactly on the calls whose audit append succeeded, and a failed append returns an error with the session map unchanged. Zero violations.
- **Verification:** integration (TEST-MCP-061)
- **Class:** exact

```test
kind := integration.
given := [agent_open_and_close_calls(200), audit_append_failure_injected(random, percent(50))].
do := [run_open_and_close_calls()].
expect := [for_each_call(session_map_changed == audit_appended), for_each_call(bindings_changed == audit_appended), failed_append_is_error == true, failed_append_session_map_unchanged == true].
```

#### AC-MCP-025.2 — Ring bound
- **Criterion:** After 5000 appends to one session, the log holds 4096 entries, `audit_dropped == 904`, and the first entry has `seq == 905`. Exact.
- **Verification:** unit (TEST-MCP-052)
- **Class:** exact

```formal
statement := holds(array.len(entries(mcp.audit_log_after(5000))) == 4096
    and audit_dropped(mcp.audit_log_after(5000)) == 904
    and seq(array.get(entries(mcp.audit_log_after(5000)), 0)) == 905).
evidence := concrete.
```

### REQ-MCP-044 — A fault between apply and audit does not lose or duplicate the entry
- **Statement:** A fault injected after the runtime applies a command and before the host writes the final outcome leaves exactly one entry for the call, with outcome `Applied` when the runtime reported success, and the response is not sent before the entry is final.
- **Priority:** must

#### AC-MCP-044.1 — Fault injection between apply and final entry
- **Criterion:** For 300 calls in which a fault is injected after the apply of the command and before the entry update, the log holds exactly one entry for each call, the entry's outcome equals the runtime's reported outcome, and no response is sent while the entry is `Pending`. Zero violations.
- **Verification:** integration (TEST-MCP-025)
- **Class:** exact

```test
kind := integration.
given := [fault_injected_after_apply_before_entry_update(300)].
do := [submit_calls_with_fault()].
expect := [entries_per_call == 1, entry_outcome == runtime_reported_outcome, responses_sent_while_pending == 0].
```

## 7. Concurrent operation and promotion

### 7.1 Concurrency model

| Rule | Statement |
|---|---|
| C-1 | Writes from all sessions are applied in runtime inbox order (R1). Within one command there is no interleaving. |
| C-2 | A session's commands keep their own order: its CommandIds are allocated and enqueued in order (§5.4). |
| C-3 | Reads (`query`, resources) are answered in one turn and are consistent with each other. |
| C-4 | An agent's edits on its own branch never change another branch's head, so they never create a precondition conflict for another session. |
| C-5 | Two sessions never write the same branch. `agent.open` gives each session a new branch; the human session's binding may not be set to an agent branch (`err:branch.checked_out_by_agent`, PER). |

### 7.2 Promotion

`promote` (generic-tools.md §6) composes `cmd:branch.fast_forward` (PER) and fast-forwards the target branch to the source
branch's head. The name `promote` is the MCP generic tool only; the command is `branch.fast_forward` (ADR-0814). Its target is the session's
`base_branch` and no other branch (`err:agent.invalid_arguments` otherwise). Version 1 supports fast-forward only
(ADR-0803): the target's head must be an ancestor of the source's head, and `expected_target_head` must equal the
target's current head. Otherwise PER rejects with `branch.head_moved` or `branch.not_fast_forward`.

When the target has moved on, the recovery is:

1. `agent_open` a new session with `base_branch` = the target (new branch, new session, new replica).
2. Replay the commands of the old branch. They are the revision records of the old session branch, in parent order,
   filtered to the old session actor. Each record's canonical command bytes (`CommandRecord.bytes`, PER) are decoded
   with the MCP decoder and submitted in one flat `txn_execute` list. The replay reproduces the content of the old branch
   up to the authored ids, which the core allocates again from the new replica. The equality check of AC-MCP-043.2 is
   `type:NormalisedContentHash::of(state, project, replica)` with the `replica` of the new session (`AgentSession.replica`), from DATA's definition (`type:NormalisedContentHash`, data-model/identity-normalised.md,
   REQ-DATA-036, ADR-0221), which replaces every id of the given replica by its rank and ignores timestamps. Each side is
   hashed with its own session's replica (`AgentSession.replica`), so a replay from a new replica and the original compare
   equal when their content is equal.
3. `promote` the new branch.

Merge of diverged histories is out of scope for version 1. The deferral is tracked as a Workgraph task by the
coordinator, not as a status document.

### REQ-MCP-026 — Promotion is a fast-forward with an expected head
- **Statement:** `promote` moves the target branch only by fast-forward to the source head, only when the target head equals `expected_target_head`, and changes nothing otherwise.
- **Priority:** must

#### AC-MCP-026.1 — Fast-forward or nothing
- **Criterion:** For 500 generated histories (target ancestor of source; target diverged; target head moved since the agent read it), promote succeeds exactly when the target is an ancestor of the source and its head equals `expected_target_head`; in every failing case the target head is unchanged and the error is PER's code. Zero violations.
- **Verification:** property (TEST-MCP-026)
- **Class:** exact

```formal
statement := all(H, mcp.promote_case,
        (holds(is_ok(cmd:branch.fast_forward(H)) == (branch.ff_walk(state(H), source(H), target(H), limit.per_dag_walk_max) \== walk.not_reached and branch.head(state(H), target(H)) == expected_head(H))))
        & (holds(\+ is_ok(cmd:branch.fast_forward(H)))
            => holds(branch.head(mcp.state_after_promote(H), target(H)) == branch.head(state(H), target(H))
                and (cmd:branch.fast_forward(H) == Err("branch.head_moved") or cmd:branch.fast_forward(H) == Err("branch.not_fast_forward"))))).
evidence := sampled(gen.PromoteCase, 500).
```

#### AC-MCP-026.2 — Promotion needs the grants, and succeeds with them
- **Criterion:** For 100 `promote` calls to `base_branch` by a session granted `write.branch` on `Branch { base_branch }` and `branch.promote` (security.md §3.1; a profile that holds `branch.promote` is a user policy, since no default profile holds it) over an ancestor history with a matching expected head, each call succeeds and moves the target to the source head. For 100 calls by a session whose grant set lacks either of the two capabilities, each returns `err:permission.denied` with no details and the target head is unchanged. Zero violations.
- **Verification:** integration (TEST-MCP-026)
- **Class:** exact

```test
kind := integration.
given := [promote_calls(100, session_grants([write.branch(Branch(base_branch)), branch.promote]), ancestor_history_with_expected_head), promote_calls(100, session_grants_lacking_one_of([write.branch(Branch(base_branch)), branch.promote]))].
do := [promote_each_granted_call(), promote_each_ungranted_call()].
expect := [granted_success_count == 100, granted_target_head == source_head, denied_result_count == 100, denied_result == Err("permission.denied"), denied_details == None(), denied_target_head_unchanged == true].
```

### REQ-MCP-043 — Promotion target and recovery
- **Statement:** `promote` accepts only the session's `base_branch` as target, and the recovery of §7.2 reproduces the old branch's content.
- **Priority:** must

#### AC-MCP-043.1 — Non-base target refused
- **Criterion:** For 200 promote calls naming a target other than the session's base branch (including `main` when the base is `release`, and another agent branch), each returns `err:agent.invalid_arguments` with `field = "target_branch"` and no head moves. Zero violations.
- **Verification:** integration (TEST-MCP-043)
- **Class:** exact

```test
kind := integration.
given := [promote_calls(200, targets_other_than_base(main_when_base_release, other_agent_branch))].
do := [promote(each_other_target)].
expect := [result == Err("agent.invalid_arguments"), error_field == "target_branch", target_heads_moved == 0].
```

#### AC-MCP-043.2 — Recovery reproduces content
- **Criterion:** For 100 generated branches of 1 to 50 commands, the recovery of §7.2 is run twice onto the same moved target, from two new sessions with replicas `R2` and `R3` (both unused in the base), and `NormalisedContentHash::of(state, project, R2)` of the first replayed head equals `NormalisedContentHash::of(state, project, R3)` of the second in 100 of 100 cases. In a second set of 100 branches where the move of the target changed no hashed content (the target's new revision differs only by timestamps), the replayed head's hash with its own replica equals the hash of the original head with the original session's replica in 100 of 100 cases. Zero differences.
- **Verification:** integration (TEST-MCP-041)
- **Class:** exact

```test
kind := integration.
given := [generated_branches(100, commands(1, 50)), target_moved_after_read, replicas_unused_in_base("R2", "R3"), generated_branches(100, commands(1, 50)), target_moved_by_timestamps_only].
do := [recover_twice(replica("R2"), replica("R3")), recover_with_own_replica_on_timestamp_move()].
expect := [equal_hash_count_r2_r3 == 100, equal_hash_count_own_replica == 100].
```

### REQ-MCP-027 — Isolated branches per session
- **Statement:** Each agent session writes only to its own branch: its branch is created at open from `base_branch`, and no command of the session is applied to any other branch (every document-targeting command of the session is applied to the branch bound to its actor, §5.1).
- **Priority:** must

#### AC-MCP-027.1 — No write to another branch
- **Criterion:** For two sessions issuing 1000 interleaved commands each on the same document, after the run every revision on the `main` branch has actor `user` or none of the agent actors, and every revision on each agent branch has that session's actor only. Zero cross-branch writes.
- **Verification:** integration (TEST-MCP-027)
- **Class:** exact

```test
kind := integration.
given := [interleaved_sessions(2, commands_each(1000)), same_document].
do := [run_interleaved_commands()].
expect := [main_revisions_actor_user_or_none == true, agent_branch_actors_own_session_only == true, cross_branch_writes == 0].
```

#### AC-MCP-027.2 — A human command after an agent call applies to the user branch
- **Criterion:** In 100 trials, an agent call on its agent branch is followed by a human command under actor `user` (no wrapping, §5.1); the human command's revision has its parent on the user branch head and the agent branch head is unchanged by it. Zero violations. The human UI's branch indicator is the UI area's obligation (UI row of _interfaces.md).
- **Verification:** integration (TEST-MCP-027)
- **Class:** exact

```test
kind := integration.
given := [trials(100), agent_call_on_agent_branch].
do := [agent_call_on_agent_branch(), human_command(actor("user"))].
expect := [human_revision_parent == user_branch_head, agent_branch_head_unchanged_by_human == true].
```

#### AC-MCP-027.3 — Library commands from an agent write the project branch
- **Criterion:** An agent envelope that issues a library command and holds its grant at project scope is accepted (persistence/library-scope.md, REQ-PER-118): the revision moves only the `project` branch, no branch head of the session's documents changes, the revision is `undoable`, and the dry run returns the result execute returns. For 200 library command envelopes per mode from sessions of the `author` profile, every response equals the response of the human actor for the same state, and one `history.undo` with a null document restores the project tables. Zero exceptions.
- **Verification:** integration (TEST-MCP-027)
- **Class:** exact

```test
kind := integration.
given := [library_command_envelope_from_agent_session, modes(execute, dry_run), library_envelopes(200, per_mode, profile("author"))].
do := [submit_library_command_each_mode(), undo_project_stack()].
expect := [for_each_mode(response == human_response), moved_heads == [project_branch()], project_tables_restored_by_undo == true, wrapping_built == false].
```

### REQ-MCP-028 — Optimistic preconditions detect stale reads
- **Statement:** A command with a document precondition whose revision is not the head of the session's branch at the time of the turn is rejected with `err:app.precondition_failed` and changes nothing.
- **Priority:** must

#### AC-MCP-028.1 — Stale precondition rejected
- **Criterion:** In 500 trials where another session advances the agent's branch between the agent's read and its write, every write with the stale precondition returns `err:app.precondition_failed` with `details.actual` equal to the current head, and the document hash is unchanged. Zero violations.
- **Verification:** integration (TEST-MCP-028)
- **Class:** exact

```test
kind := integration.
given := [trials(500), other_session_advances_agent_branch_between_read_and_write].
do := [write_with_stale_document_precondition()].
expect := [write_result == Err("app.precondition_failed"), details_actual == current_head, document_hash_unchanged == true].
```

### REQ-MCP-040 — Command identifiers are allocated in submission order, and retries cannot apply twice
- **Statement:** The CommandIds of one session are allocated under its submit lock and enqueued in allocation order (§5.4), and a state-changing call whose outcome is unknown is retried only with a document precondition.
- **Priority:** must

#### AC-MCP-040.1 — Eight concurrent calls per session
- **Criterion:** For 200 trials of eight concurrent state-changing calls on one session, the eight CommandIds are pairwise distinct, consecutive, and applied in increasing order; no call returns `err:app.stale_command_id`. Zero violations.
- **Verification:** integration (TEST-MCP-049)
- **Class:** exact

```test
kind := integration.
given := [trials(200), eight_concurrent_state_changing_calls(one_session)].
do := [submit_concurrently(8)].
expect := [command_ids_pairwise_distinct == true, command_ids_consecutive == true, applied_in_increasing_order == true, stale_command_id_results == 0].
```

#### AC-MCP-040.2 — Retry after an unknown outcome
- **Criterion:** For 200 trials in which the first attempt of a state-changing call is applied but its response is discarded, the retry with the precondition of §5.4 returns `err:app.precondition_failed`, and the head revision advanced by exactly one. Zero violations.
- **Verification:** integration (TEST-MCP-049)
- **Class:** exact

```test
kind := integration.
given := [trials(200), first_attempt_applied_response_discarded].
do := [retry_with_precondition()].
expect := [retry_result == Err("app.precondition_failed"), head_revision_advanced_by == 1].
```

#### AC-MCP-040.3 — Ninth call in flight is refused
- **Criterion:** For 100 trials of nine concurrent state-changing calls on one session, the first eight calls to reach the in-flight check are allocated and enqueued, and the ninth returns `err:agent.too_many_inflight` with `limit = 8` before any CommandId is allocated for it. The eight CommandIds stay pairwise distinct and consecutive, and no call returns `err:app.stale_command_id`. Zero violations.
- **Verification:** integration (TEST-MCP-049)
- **Class:** exact

```test
kind := integration.
given := [trials(100), nine_concurrent_state_changing_calls(one_session)].
do := [submit_concurrently(9)].
expect := [ninth_result == Err("agent.too_many_inflight"), ninth_limit == 8, ninth_command_id == None(), first_eight_enqueued == 8, command_ids_pairwise_distinct == true, command_ids_consecutive == true, stale_command_id_results == 0].
```

## 8. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.mcp_session_max` | `64` | open agent sessions | `REQ-MCP-038` |
| `limit.mcp_sessions_list_max` | `64` | views per `qry:agent.sessions` call | `REQ-MCP-038` |
| `limit.mcp_audit_page_max` | `1000` | entries per `qry:agent.audit` call | `REQ-MCP-025` |

### cmd:agent.open — Open an agent session

- **Satisfies:** REQ-MCP-025, REQ-MCP-027, REQ-MCP-042
- **Gating:** REQ-MCP-016, REQ-MCP-025, REQ-MCP-027, REQ-MCP-038, REQ-MCP-042, REQ-MCP-049
- **Effects:** none
- **Limits:** limit.mcp_session_max
- **Payload:** `type:AgentOpenPayload` (§9).
- **Result:** `type:AgentOpenResult` (§9). The token is not in the result; the host adds it to the tool result as the field `token`, outside the `AgentOpenResult` value (§2.2).
- **Errors:** `err:agent.session_limit` (details `limit` = 64, `actual`); `err:agent.invalid_arguments` (details `field`) for a bad label or an unknown `base_branch`; `err:app.invalid_payload` when the `scope` field is missing (no default); `err:permission.invalid_scope` (details `scope_kind` = `host`) for a `Host` scope (rule G9); `err:permission.invalid_name` when `profile` is not a key of `GrantPolicy` (rule G8b); `err:agent.token_in_use` (details `actor`) when the `TokenRecord` key already belongs to a session, open or retained; `err:permission.denied` for any command of the `bootstrap` actor other than `agent.open` (G8b), and for an `Agent` actor, which never opens a session (G2(d); the core refuses it before this table is read); `err:branch.name_exists` (PER) when `branch_name` is already a branch of `document`.
- **Undo:** None (session state). The branch creation is a PER ref change inside the same transition; PER records it without a revision.
- **Surfaces:** MCP tool `agent_open` (the one tool that a connection without an agent session may call, security.md §1); CLI: none (agent sessions are served by `mcp`, cli.md §4.3).

Algorithm (runs inside the transition of the envelope):

0. Authorize the envelope first (rulings R2.3): the `bootstrap` actor may issue only `cmd:agent.open`, under rule G8b
   (security/grants.md §2), before any other check except payload decoding. Any other command of that actor returns
   `err:permission.denied` and changes nothing.
1. Decode the payload. `scope` is required; a missing `scope` is `err:app.invalid_payload` (grants.md, G8b). Then check the label: a `label` that does not match `[a-z0-9][a-z0-9-]{0,31}` is `err:agent.invalid_arguments` with `field = "label"`, before the host-scope, profile and branch checks of the later steps (a malformed label is a decoding-level error, as a missing `scope` is).
2. Rule G9, a fixed shape check before any grant rule: a `Host` scope returns `err:permission.invalid_scope` with `scope_kind = "host"`.
3. Rule G8b: `profile` must be a key of `GrantPolicy`, else `err:permission.invalid_name`. The bootstrap actor gives no explicit
   capability, so G8 is not applied to its profile grants. The profile is the user's policy, not the agent's request. `trusted`
   (ADR-1168) is accepted here only as the user's connection policy entry, never as a request of an agent (§4).
4. Reject if the session map holds 64 open entries (`err:agent.session_limit`). If the map holds 64 records and some
   are closed, remove the closed record with the smallest `opened_at` (ties: smallest ActorId) first (§3.4), and for the actor of
   the record removed call `evict_actor(session, actor)` (ARCH state-model §2.5) in the same transition, so that the entries of that
   actor in `last_command_per_actor`, `branch_bindings`, `selection` and `sim` are removed with the record. The `bootstrap` actor
   of this envelope and the `user` actor are never evicted.
5. Compute `actor = "agent-" + hex(token_record[0..12])`; reject with `token_in_use` if the map holds that key.
6. Create the branch `branch_name` from `base_branch` (refused with `err:branch.name_exists` if it exists; `base_branch` must
   exist, else `err:agent.invalid_arguments`, field `base_branch`). Insert `AgentSession { actor, label, replica, token_record,
   document, base_branch, branch = branch_name, profile, scope, granted, status = Open, opened_at = issued_at, closed_reason = None }`,
   and install the binding of `actor` for `document` to `branch_name` (§5.1).
7. Install the granted set in this same transition as `session.permissions` (grants.md §3, security.md §3.1), with
   `GrantSource::Profile { profile, granted_by = bootstrap actor }`. A refused opening creates neither the session, the
   branch nor any grant.
8. Return `AgentOpenResult`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `envelope.actor(Envelope) == bootstrap and envelope.command(Envelope) \== agent.open` | `err:permission.denied` | `REQ-MCP-042`, `ADR-0809` |
| 2 | `\+ has_field(Payload, scope)` | `err:app.invalid_payload` | `AC-SEC-005.5` |
| 3 | `label_invalid(Label)` | `err:agent.invalid_arguments` | `REQ-MCP-027` |
| 4 | `scope_kind(Scope) == host` | `err:permission.invalid_scope` | `AC-SEC-005.5` |
| 5 | `\+ grant_policy_has(Profile)` | `err:permission.invalid_name` | `ADR-0809` |
| 6 | `open_session_count(State) >= limit.mcp_session_max` | `err:agent.session_limit` | `REQ-MCP-038` |
| 7 | `map.has(agent_sessions(session(State)), actor_of_token(TokenRecord))` | `err:agent.token_in_use` | `ADR-0802` |
| 8 | `\+ branch_exists(Document, BaseBranch)` | `err:agent.invalid_arguments` | `REQ-MCP-027` |
| 9 | `branch_exists(Document, BranchName)` | `err:branch.name_exists` | `REQ-MCP-027` |
| 10 | `true` | `ok(agent.opened_state(State, Payload), agent.opened_result(Payload), [])` | `REQ-MCP-042`, `REQ-MCP-027`, `AC-SEC-005.4` |

Helper atoms of the table. `envelope.actor(E)` and `envelope.command(E)` are the actor and the command of the command envelope of the call. `has_field(P, scope)` is true when the decoded payload `P` carries the field `scope`. `scope_kind(S)` is the kind of the scope argument, `host` for a `Host` scope. `grant_policy_has(P)` is true when the profile name `P` is a key of `GrantPolicy` (rule G8b). `open_session_count(State)` is the number of records of `agent_sessions` whose status is `Open`. `actor_of_token(K)` is the text `agent-` followed by the lower-case hexadecimal text of the first 12 bytes of the token record key `K` (step 5). `label_invalid(L)` is true when `L` does not match `[a-z0-9][a-z0-9-]{0,31}` (type:AgentOpenPayload). `branch_exists(D, N)` is true when `N` is a branch of document `D` (PER). The capability set of the new session is that of profile `Profile` at the child scope (step 7); it is a profile of the validated policy and needs no coverage check, because the opener is the bootstrap actor, `Host` or `Human` (rule G8). `agent.opened_state(State, P)` is the state after steps 6 and 7: the closed record removed by step 4 when the map is full, the session record with status `Open`, its binding of §5.1 and its granted set. `agent.opened_result(P)` is the `AgentOpenResult` of step 8 without the token, which the host adds (§2.2).

### cmd:agent.close — Close an agent session

- **Satisfies:** REQ-MCP-025, REQ-MCP-038
- **Gating:** REQ-MCP-016, REQ-MCP-025, REQ-MCP-038
- **Effects:** none
- **Limits:** none
- **Payload:** `{ session: ActorId, reason: CloseReason }`. The field `session` is `#[mcp(host_filled)]`: the tool `agent_close` takes `{ reason }` only and the host fills `session` with the session of the call (tool-generation.md §3.3). Rule C-H (one rule for every close): the envelope actor is the
  session itself for `AgentRequest`, and the `host` actor (trust Host, which holds every capability by base rights, SEC §3)
  for `IdleTimeout` and `HostShutdown`. For `AgentRequest` the `session` field must equal the envelope actor; any other
  value is `err:agent.invalid_arguments` (`field = "session"`). The `host` actor submits one close per open session in
  the sweep of §3.3 and at shutdown (hosting.md §2.3).
- **Result:** `()`. Removes the session's grants and its binding of §5.1 (the branch is kept).
- **Errors:** `err:agent.invalid_arguments` (details `field` = `session`, the rule of the Payload paragraph above); `err:agent.session_closed` when already closed (details `reason`); `err:agent.unknown_session` when the session
  has no record (including one removed by §3.4).
- **Undo:** None.
- **Surfaces:** MCP tool `agent_close`; CLI: none (cli.md §4.3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `envelope.is_agent_request(Envelope) and Session \== envelope.actor(Envelope)` | `err:agent.invalid_arguments` | `AC-MCP-038.3` |
| 2 | `\+ map.has(agent_sessions(session(State)), Session)` | `err:agent.unknown_session` | `REQ-MCP-038` |
| 3 | `session_status(State, Session) == Closed()` | `err:agent.session_closed` | `REQ-MCP-038` |
| 4 | `true` | `ok(agent.closed_state(State, Session, Reason), none(), [])` | `AC-MCP-038.3`, `REQ-MCP-038` |

Helper atoms of the table. `envelope.is_agent_request(E)` is true when the envelope `E` is the `AgentRequest` close of rule C-H, so that the `session` field must name the envelope actor; the `host` actor's closes are not checked by row 1. `session_status(S, Id)` is `Open` or `Closed`, the status of the record of `Id` in `agent_sessions(session(S))`. `agent.closed_state(S, Id, R)` is the state in which the grants and the binding of `Id` are removed in the same transition, the record has status `Closed` and closed reason `R`; the branch is kept (Result of §8).

## 9. Payload and result types

### type:AgentOpenPayload

- **Owner:** MCP

```rust
pub struct AgentOpenPayload {
    pub label: SmolStr,                                  // [a-z0-9][a-z0-9-]{0,31}
    pub document: Id<Document>,                          // DATA
    pub base_branch: SmolStr,                            // PER branch name; must exist
    #[mcp(host_filled)] pub profile: ProfileName,        // SEC; from the connection's policy entry; a key of GrantPolicy
    #[mcp(host_filled)] pub scope: ScopeArg,             // SEC; required, no default; from the connection's policy entry
    #[mcp(host_filled)] pub token_record: [u8; 32],      // key of the SEC TokenRecord (§2.2)
    #[mcp(host_filled)] pub replica: ReplicaId,          // DATA
    #[mcp(host_filled)] pub branch_name: SmolStr,        // "agent/<label>-<hash8>"
}
```

### type:AgentOpenResult

- **Owner:** MCP

```rust
pub struct AgentOpenResult {
    pub actor: ActorId,                 // ARCH
    pub branch: SmolStr,
    pub replica: ReplicaId,             // DATA
    pub profile: ProfileName,           // SEC
    pub scope: ScopeArg,                // SEC
    pub granted: Vec<Capability>,       // SEC
}
```

### type:CloseReason

- **Owner:** MCP

```rust
#[serde(rename_all = "snake_case")]
pub enum CloseReason { AgentRequest, IdleTimeout, HostShutdown }   // JSON: "agent_request" | "idle_timeout" | "host_shutdown"
```

### type:AgentSession

- **Owner:** MCP

```rust
pub struct AgentSession {
    pub actor: ActorId,                    // derived from token_record (§2.1)
    pub label: SmolStr,
    pub replica: ReplicaId,
    pub token_record: [u8; 32],           // key of the SEC TokenRecord (host-hardening.md §2.1); no token digest is stored here
    pub document: Id<Document>,            // DATA
    pub base_branch: SmolStr,
    pub branch: SmolStr,                   // "agent/<label>-<hash8>"
    pub profile: ProfileName,              // SEC; key of GrantPolicy (capabilities.md §9)
    pub scope: ScopeArg,                   // SEC; the child scope of G8/G9 (permission-commands.md)
    pub granted: Vec<Capability>,          // the profile's capabilities at `scope`
    pub status: OpenOrClosed,
    pub closed_reason: Option<CloseReason>,
    pub opened_at: Timestamp,              // ARCH envelope issued_at, metadata
}
```

The session record is part of `SessionState` (ARCH, field `agent_sessions`). It holds no audit data: audit logs are host
state (§6.1). `AgentSession`, `AgentOpenPayload`, `AgentOpenResult` and `CloseReason` are placed in the core state crate
`eidovra-agent` (rulings R1.1; ADR-0107), because `Command` and `SessionState` name them. They are Noema definitions
emitted as Rust (ADR-0015); the shapes above are the emitted types.

### type:AgentSessionView

- **Owner:** MCP

```rust
pub struct AgentSessionView {
    pub actor: ActorId,
    pub label: SmolStr,
    pub branch: SmolStr,
    pub base_branch: SmolStr,
    pub document: Id<Document>,
    pub profile: ProfileName,
    pub scope: ScopeArg,                 // recorded for every session (CI-SEC-08)
    pub granted: Vec<Capability>,
    pub status: OpenOrClosed,
    pub closed_reason: Option<CloseReason>,
    pub opened_at: Timestamp,
}
```

### type:OpenOrClosed

- **Owner:** MCP

```rust
pub enum OpenOrClosed { Open, Closed }
```

### type:AgentCommand

- **Owner:** MCP
- **Placement:** core state crate `eidovra-agent` (ADR-0107, rulings R1.1). `Command::Agent(AgentCommand)` in commands.md §1 names it.

```rust
pub enum AgentCommand {
    Open(AgentOpenPayload),              // cmd:agent.open (§8)
    Close { session: ActorId, reason: CloseReason }, // cmd:agent.close (§8); `session` is #[mcp(host_filled)]
}
```

### type:AgentQuery

- **Owner:** MCP
- **Placement:** core state crate `eidovra-agent` (ADR-0107). `QueryRequest::Agent(AgentQuery)` in queries.md names it.

```rust
pub enum AgentQuery {
    Session { session: ActorId },                          // qry:agent.session (§10)
    Sessions { status: Option<OpenOrClosed>, limit: u32 }, // qry:agent.sessions (§10)
}
// qry:agent.audit is not a variant: it is answered by the host outside QueryRequest (§10, §9 AuditPage).
```

### type:AgentQueryResult

- **Owner:** MCP
- **Placement:** core state crate `eidovra-agent` (ADR-0107). `QueryResult::Agent(AgentQueryResult)` in queries.md names it.

```rust
pub enum AgentQueryResult {
    Session(AgentSessionView),
    Sessions(Vec<AgentSessionView>),   // ascending ActorId order
}
```

`AgentQueryResult` has no audit variant. The audit log is host state (§6.1), and every type inside `QueryResult` must be a
core type (rulings R1.1). `qry:agent.audit` is therefore answered outside `QueryResult`, by the host, through the host
result type `type:AuditPage` below.

### type:AuditPage

- **Owner:** MCP
- **Placement:** host state, not a core crate (§6.1, rulings R1.1). It is the host-answered result of `qry:agent.audit` (§10) and
  is returned in the host result envelope of tool-generation.md §4. It is not a `QueryResult` variant and no core type names it.
  `AuditEntry` and `AuditOutcome` (§6.2) are host state for the same reason.

```rust
pub struct AuditPage {
    pub entries: Vec<AuditEntry>,      // seq > since_seq, ascending, at most `limit`
    pub dropped: u64,
    pub last_seq: u64,
}
```

## 10. Queries

Every core query travels as `QueryEnvelope { actor, request }` (rulings R2.2). For an agent session the actor is the actor of
the token record presented in the header (§2.2), i.e. the session's ActorId, and `query` authorizes the envelope as data with `Read(<ns>)` (security.md §2.1, M-9). The host-answered
`qry:agent.audit` is not a `QueryRequest`: the host checks `read.agent` for the calling session (security.md M-9) with the same
grant set before it reads its log, and no core `query` function sees it (ARCH totality is kept; DEF-ARCH-R7-862 asks ARCH to record the host-answered class).

### qry:agent.session — One session's view

- **Satisfies:** REQ-MCP-025, REQ-MCP-038
- **Gating:** REQ-MCP-016, REQ-MCP-025, REQ-MCP-038, REQ-MCP-049
- **Limits:** none
- **Parameters:** `{ session: ActorId }`.
- **Result:** `AgentSessionView`. Never includes the `TokenRecord` key or any token text.
- **Errors:** `err:agent.unknown_session` (details `session`).
- **Surfaces:** MCP tool `agent_session`; resource `eidovra://agent/{session}`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(agent_sessions(session(State)), Session)` | `err:agent.unknown_session` | `REQ-MCP-038` |
| 2 | `true` | `ok(agent.session_view(State, Session))` | `REQ-MCP-049`, `REQ-MCP-038` |

`agent.session_view(S, Id)` is the `AgentSessionView` of the record of `Id`, which holds no `TokenRecord` key and no token text.

### qry:agent.sessions — Sessions

- **Satisfies:** REQ-MCP-025, REQ-MCP-038
- **Gating:** REQ-MCP-016, REQ-MCP-025, REQ-MCP-038
- **Limits:** limit.mcp_sessions_list_max
- **Parameters:** `{ status: Option<OpenOrClosed>, limit: u32 }` with `limit` in `1..=64`.
- **Result:** views in ascending ActorId order, at most `limit` of them (the first `limit`).
- **Errors:** `err:agent.invalid_limit` (details `limit`, `max = 64`).
- **Surfaces:** MCP tool `agent_sessions`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit < 1 or Limit > limit.mcp_sessions_list_max` | `err:agent.invalid_limit` | `REQ-MCP-038` |
| 2 | `true` | `ok(agent.session_views(State, Status, Limit))` | `REQ-MCP-038` |

`agent.session_views(S, Status, Limit)` is the `AgentSessionView` of every record whose status is `Status`, or of every record when `Status` is `None()`, in ascending ActorId order, truncated to the first `Limit` views (as `qry:agent.audit` pages). `Limit` is validated by row 1 and then truncates the list.

### qry:agent.audit — Audit entries (answered by the host)

- **Satisfies:** REQ-MCP-025, REQ-MCP-044
- **Gating:** REQ-MCP-016, REQ-MCP-025, REQ-MCP-044
- **Limits:** limit.mcp_audit_page_max
- **Parameters:** `{ session: ActorId, since_seq: Option<u64>, limit: u32 }` with `limit` in `1..=1000`.
- **Result:** `{ entries: [AuditEntry], dropped: u64, last_seq: u64 }`: entries with `seq > since_seq` in ascending order, at most `limit` (all retained entries from the first when `since_seq` is `None`).
- **Errors:** `err:agent.unknown_session` (the session is not open in this host process and has no log); `err:agent.invalid_limit` (details `limit`, `max = 1000`).
- **Answered by:** the host (§6.1), not the core `query` function. The host reads the log of the session in its own memory and
  returns `type:AuditPage` (§9) in the host result envelope. The query is still a `qry:` identifier of the registry and is listed in [_interfaces.md](_interfaces.md) as host-answered.
- **Surfaces:** MCP tool `agent_audit`; resource `eidovra://agent/{session}` (summary only); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ audit.has_log(McpHost, Session)` | `err:agent.unknown_session` | `REQ-MCP-025` |
| 2 | `Limit < 1 or Limit > limit.mcp_audit_page_max` | `err:agent.invalid_limit` | `REQ-MCP-025` |
| 3 | `true` | `ok(audit.page(McpHost, Session, SinceSeq, Limit))` | `REQ-MCP-025`, `REQ-MCP-044` |

Helper atoms of the table. `audit.has_log(H, Id)` is true when the host `H` holds the audit log of session `Id`, open in this process or retained after its close (§6.1). `audit.page(H, Id, SinceSeq, Limit)` is the `AuditPage` of §9 of the entries whose `seq` is greater than `SinceSeq`, ascending, at most `Limit` of them. `SinceSeq = None()` means from the first retained entry of the log, so the first page needs no cursor. The checks run in the order of the rows: the unknown session first, then the limit.

## 11. Error codes

| Code | Condition | Details keys |
|---|---|---|
| `err:agent.unknown_session` | the header token has no `TokenRecord` of an open session, or an ActorId is not known | `session` (ActorId lookups only; the token is never echoed) |
| `err:agent.session_closed` | a call on a closed session | `reason` |
| `err:agent.session_required` | a tool other than `agent_open` called with no token header and no bound stdio session (security.md §1); any tool, `agent_open` included, called on a stdio connection whose binding was removed (§2.4) | `tool` |
| `err:agent.session_limit` | 65th open session | `limit`, `actual` |
| `err:agent.token_in_use` | `agent.open` with a `TokenRecord` key already known | `actor` |
| `err:agent.invalid_arguments` | any argument rule of tool-generation.md §5 or of this file | `field`, `pointer` |
| `err:agent.invalid_limit` | a list limit out of range | `limit`, `max` |
| `err:agent.too_many_inflight` | 9th call in flight | `limit` = 8 |
| `err:agent.subscription_limit` | 257th subscription | `limit` = 256 |
| `err:agent.result_too_large` | serialized response above 8 MiB (protocol.md §11) | `limit` = 8388608, `actual` |
| `err:agent.bad_uri` | resource URI failing §1.1 of resources.md | `uri` |
| `err:agent.unsupported_option` | CLI option with no equivalent (for example `--list-layers`, cli.md §5) | `option` |

Codes of other owners that MCP returns unchanged: `app.*`, `txn.*`, `branch.*`, `revision.*`, `permission.*`, `job.*`,
`validate.*`, `render.*`, `export.*`, `store.*`.

## 12. Invariants and persistence

### INV-MCP-001 — Token never persisted or logged
- **Statement:** No token text and no token-derived value other than the stored `TokenRecord` keys (security.md §4.2) appears in any `AppState` field, command payload, revision, diagnostic record, audit entry or log line.
- **Verification:** static-analysis, property over generated sessions (TEST-MCP-025)

```formal
statement := all(R, mcp.session_run, all(C, mcp.persisted_channel,
        holds(array.all(mcp.channel_strings(R, C), X => (\+ mcp.contains_token_value(X)))))).
evidence := universal.
```

### INV-MCP-002 — ActorId and branch agree
- **Statement:** For every open agent session `s`, `s.branch` is a branch of `s.document`, no other open session has the same branch, and `s.actor` is derived from `s`'s `TokenRecord` key.
- **Verification:** property (TEST-MCP-027)

```formal
statement := all(T, mcp.session_table,
        holds(array.all(mcp.open_sessions(T), S => branch.belongs_to(state(T), branch(S), document(S)) and actor(S) == mcp.actor_of_token_key(token_key(S)))
            and (\+ array.has_repeat(array.map(mcp.open_sessions(T), S => branch(S)))))).
evidence := universal.
```

### Persistence

Agent session records are session state and are not persisted in the project store (PER; contracts §3). Restarting the
host ends every session (`HostShutdown` at a clean stop; the sessions are gone after a crash). Their branches and the
revision records remain in the project for inspection and for the recovery of §7.2. The bootstrap actor is created anew
at each host start.

## 13. Platform, security, testing

- Platform: identical on all targets; the host alone draws entropy (ADR-0201).
- Security: sessions are the only authority for agent writes; grants live in `session.permissions` and are revoked with the session.
- Testing: TEST-MCP-025, 026, 027, 028, 038, 040, 041, 043, 049, 052, 058 in [tests.md](tests.md).
