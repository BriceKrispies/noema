# Grants, escalation and the authorization function

Owner: SEC. Index: [index.md](index.md). Model and target resolution: [capabilities.md](capabilities.md) §1 to §4.
Decisions: [ADR-1000](../decisions/ADR-1000.md) (authorization in transition; its query clause is superseded by ADR-1018),
[ADR-1002](../decisions/ADR-1002.md), [ADR-1011](../decisions/ADR-1011.md), [ADR-1012](../decisions/ADR-1012.md),
[ADR-1017](../decisions/ADR-1017.md), [ADR-1018](../decisions/ADR-1018.md). Order of checks: ARCH [transition.md](../architecture/transition.md) §2 (step 1)
and [queries.md](../architecture/queries.md) §1; rulings-r1 R2.2, R2.3 and R7.2.

## 1. Overview

The grant rules G1 to G9 say how grants are created, changed and bounded. Section 4 is the one pure function that
`transition` calls first, before every other envelope check except payload decoding. Section 5 is the function that `query`
calls first, before it reads. Both use `covers` and `scope_covers` (capabilities.md §5). The functions are in the module
`authz` of `eidovra-core` (ADR-0130).

## 2. Grant rules

| Rule | Statement |
|---|---|
| G1 | `permission.grant` adds one `(capability, scope)` with `GrantSource::Manual`. If that key is already present the command is a no-op: `changed = false`, `revision` unchanged, result `Ok`. |
| G2 | Who may change grants. (a) `grant`, `apply_profile` and `set_policy`: only `Host` and `Human` actors. An `Agent` is refused with `err:permission.denied` whatever it holds. (b) `revoke(actor, capability, scope)`: `Host` or `Human`, or an `Agent` whose own `write.permission` grant has a scope `S` with `scope_covers(S, scope)`. (c) `revoke_all(actor)`: `Host` or `Human` only, because no agent holds a Host-scope grant (G9). An `Agent` caller is refused in §4 step 2 whatever it holds, so the answer does not depend on target resolution (DEF-SEC-R11-503). (d) `cmd:agent.open`: only the `bootstrap` connection (G8b), `Host` and `Human`; an `Agent` is refused with `err:permission.denied` whatever it holds (§4 step 2). |
| G3 | No escalation, and no runtime grant path. A capability set comes from the base rights of `Host` and `Human` and from the validated `GrantPolicy` only: the commands that install grants (`permission.grant`, `permission.apply_profile`, `cmd:agent.open`) are refused for an `Agent` (G2), and no profile holds a capability that `Host` or `Human` lacks (G4). |
| G4 | `host.*` capabilities are held only as base rights (capabilities.md §3.2) and are never granted. `permission.grant` names no `host.*` capability: its text is refused with `err:permission.invalid_capability`. A profile containing a `host.*` capability is invalid (`err:permission.policy_invalid`, policy validation), so `apply_profile` and `agent.open` never install one. |
| G5 | `permission.revoke` removes one exact `(capability, scope)` key. Revoking an absent key returns `err:permission.grant_not_found`. Revoking an actor of trust `Host` or `Human` returns `err:permission.actor_is_base` (a base right has no grant to remove; the same code as a grant to that actor). |
| G6 | `permission.apply_profile` grants each capability of the named profile at the given `ScopeArg`, with `GrantSource::Profile`. A profile capability already held is counted in `already_held_count`. The scope must not be `Host` for an `Agent` target (G9). |
| G7 | Grants of an agent change only through `permission.*` commands (G2) and the host's `agent.close`, which revokes every grant of that actor. |
| G8 | The grants of an opened agent come from one profile of the validated `GrantPolicy` (G8b). The opener of `cmd:agent.open` is the bootstrap connection, `Host` or `Human` (G2(d)); an `Agent` opener is refused with `err:permission.denied` in §4 step 2, so no opener can give a child a capability or scope it does not hold: the profile holds no capability that the opener lacks (G4), and the child's `ScopeArg` is a required payload field with no default. |
| G8b | Bootstrap connections (capabilities.md §3.1) may issue only `cmd:agent.open`, and only with a profile name of `GrantPolicy`, never with explicit capabilities. The payload of `cmd:agent.open` is therefore the profile name (a key of `GrantPolicy`) and the required `ScopeArg` of G8; no capability list is part of the payload (ADR-0815 decision 4). The child's scope must be `Project` or narrower (G9). The profile's capabilities are granted without G8, because the policy is the user's configuration and the bootstrap connection holds the same discovery token that the user's own tools hold (ADR-1005 residual).G8b also authorizes the effects of the `agent.open` transition itself, as one unit: the creation of the session branch `branch_name` from `base_branch` (agent-sessions.md §8, step 6), the insertion of the `AgentSession`, the binding of §5.1 and the installation of the profile's grants (step 7). `authorize` returns `Ok` for the bootstrap actor in step 1, so the permission steps 3 and 4 do not run for it and no separate `Write(branch)` or `Write(document)` permission is required for the new branch; a refused opening creates no branch. The bootstrap actor holds no capability: `resolve_actor` gives it trust `None`, it has no entry in `session.permissions.actors`, and `has_right` is never evaluated for it. Its only authority is this G8b exception for `cmd:agent.open`, and every other command or query of the `bootstrap` actor returns `err:permission.denied`. The closes of agent-sessions.md §8 are not G8b: the `host` actor (trust `Host`) holds `Write(agent)` by base rights (capabilities.md §3.1, `has_right` returns true for `Host`) for the closes with reason `IdleTimeout` and `HostShutdown`, and an `AgentRequest` close is authorized by the session's own `Write(agent)` grant of its profile at the session's recorded scope (capabilities.md §4.2, row `cmd:agent.close`). |
| G9 | No `Agent` or `Bridge` grant has scope `Host`. A request for one returns `err:permission.invalid_scope` with `scope_kind = "host"`. This is a fixed rule about the shape of the request: `authorize` step 2a (§4) checks it before step 3, and returns `err:permission.invalid_scope` with `scope_kind = "host"` for every actor that holds `Write(agent)` and is not an `Agent` (`Host`, `Human`), and for the bootstrap connection under G8b. |
| G10 | Confirmation is a trust rule (amended by ADR-1168). An envelope whose command payload has `confirmed = true` is accepted from an actor of trust `Host` or `Human` (PER commands-project-document.md §1, rule 3). An `Agent` may set it only when its entry holds `destructive.confirm` with source `GrantSource::Profile { profile = trusted }`, which is the one profile that installs that right (capabilities.md §9). Any other `Agent` that sets it is refused with `err:permission.denied`, whatever grants it holds: a `destructive.confirm` grant from any other source, or from `permission.grant`, does not open the check. The check is fixed, not data: no profile other than `trusted` and no grant can change it. In a `cmd:txn.apply` the check runs on each child envelope (§4 step 2b). |
| G12 | The `trusted` profile (ADR-1168). `trusted` is `author` plus `destructive.confirm` and `history.rewrite` (capabilities.md §9). A `Host` or `Human` actor grants it per agent session with `permission.apply_profile` at the session's scope (G6), or names it in the profile choice of a `cmd:agent.open` it issues itself (G8b). It is per session only: the saved connection policy entry `mcp.agent_profile` may not name it, and a bootstrap connection configured with it is refused (row T9; mcp/security.md §3.4; ADR-1168 item 3). An `Agent` that applies it to itself is refused by G2(a). It is never a default. A `Host` or `Human` actor revokes either extra right with `permission.revoke` (G5); from then on the session's `confirmed = true` calls are refused by G10 and its history rewrites by §4 step 4. Every destructive or history-rewriting call of such a session is audited (audit-and-secrets.md rule C8). The refusals of G2, G8b, G9 and G11 are unchanged for it. |
| G11 | Job commands are not agent commands. `cmd:job.progress` is `Host` only (its capability is `host.effects`, capabilities.md §4.2). `cmd:job.cancel` is `Host` or `Human`. An `Agent` (and so the `bridge`) that names either is refused with `err:permission.denied` whatever it holds, so no profile can give it job control (DEF-SEC-R11-504). |
| G13 | The embedding namespace is not an agent namespace. `cmd:embed.attach` and `cmd:embed.detach` are refused for an `Agent` (and so the `bridge`) with `err:permission.denied` whatever it holds (§4 step 2), and no default profile holds `Read(embed)` or `Write(embed)` (capabilities.md §9), so an `Agent` reaches no `qry:embed.*` either. The embedding engine is `Host` trust for its session (capabilities.md §3.1; ADR-1169). |

### 2.1 Decision table of the `trusted` profile (ADR-1168)

| Case | Actor and grant state | Command | Result | Rule |
|---|---|---|---|---|
| T1 | `Agent` whose session holds `trusted` (so `destructive.confirm` from `Profile { trusted }`) at the command's scope | a command with `confirmed = true` and its own rights | accepted and executed; one `TrustedCall` record | G10, G12, audit C8 |
| T2 | `Agent` holding `author` only | the same command with `confirmed = true` | `err:permission.denied`, no state change | G10 |
| T3 | `Agent` holding `destructive.confirm` from a source other than `trusted` (a manual grant) | the same command with `confirmed = true` | `err:permission.denied`, no state change | G10 |
| T4 | `Agent` (any grants) | `permission.apply_profile` naming `trusted`, including for its own actor | `err:permission.denied` | G2(a) |
| T5 | `Host` or `Human` | `permission.apply_profile` naming `trusted` at a session's `Project`, `Document` or `Branch` scope | applied; the session holds the 2 extra rights from then on | G2(a), G6, G12 |
| T6 | `Host` or `Human` | `permission.revoke` of `destructive.confirm` for the session | the grant is removed; the session's next `confirmed = true` call is refused | G5, G10 |
| T7 | `Agent` holding `trusted` | `permission.grant`, `permission.revoke_all`, `permission.set_policy`, `agent.open` or `job.cancel` | `err:permission.denied`, whatever it holds | G2, G8b, G11, G12 |
| T8 | `Agent` holding `trusted` | a `cmd:document.revert` with `confirmed = true` on a dirty document | accepted and executed; one `TrustedCall` record naming `document.revert` | §4.2 row, G10, audit C8 |
| T9 | bootstrap connection whose saved `mcp.agent_profile` is `trusted` | `cmd:agent.open` | `err:permission.denied`, no session; log reason `mcp.agent_profile.trusted_not_allowed` | G12, ADR-1168 item 3 |

## 3. State and revision

- A `permission.*` command changes only `session.permissions`. It writes no revision, adds no undo entry and is not part of
  a `txn` undo group (PER rule for session-only commands).
- A denied command changes nothing (INV-SEC-001).
- `cmd:agent.open` creates the agent session and installs its grants (`session.permissions`) in one transition, after the
  profile name and the scope have been validated (G8b, G9; rulings-r1 R7.2). A refused opening creates neither the session nor any grant. No
  separate command installs grants for a new session.
- `revision` increases by exactly one when a command changes the grant state, and only then: a new grant (G1); a revoke
  that removes at least one key; a `revoke_all` that removes at least one key; an `apply_profile` that adds at least one
  grant. A permission-policy change advances the revision only when the set of grants changes: `set_policy` changes the policy in force and no grant, so it leaves `revision` unchanged and reports `changed = true` when the policy differs from the one in force. A successful no-op leaves `revision` unchanged and `changed`
  equal to `false` in every case.
- Grants are not persisted in the project store and are not part of revisions. The policy is restored from the
  preference file at start.

## 4. The authorization function

```rust
/// Pure. Called by transition as its first step after payload decoding (ARCH transition.md §2, step 1; rulings-r1 R2.3),
/// in Execute and DryRun mode alike. Lives in eidovra-core, module authz (ADR-0130).
pub fn authorize(state: &AppState, env: &CommandEnvelope) -> Result<(), CommandError>;
```

```text
authorize(state, env):
 1. (trust, entry) := resolve_actor(state, env.actor)               // capabilities.md §3.1
    if env.actor == "bootstrap":
        if env.command is cmd:agent.open and rule G8b holds:
            if the ScopeArg of env.command is Host: return invalid_scope with scope_kind = "host"   // G9
            return Ok
        return denied
    if trust is None:
        return denied
 2. if trust == Agent and env.command is one of permission.grant, permission.apply_profile, permission.set_policy,
        permission.revoke_all, agent.open, job.progress, job.cancel, embed.attach, embed.detach:
        return denied                                                 // G2(a), G2(c), G2(d), G11, G13
    if trust == Agent and the payload of env.command has confirmed = true
        and not (entry.grants has (DestructiveConfirm, s) for some s with source Profile { profile = trusted }):
        return denied                                                 // G10 (ADR-1168; a transaction is not such a payload; its children are checked in 2b)
 2a. if env.command is cmd:agent.open and its ScopeArg is Host
        and has_right(trust, env.actor, entry, Permission{ capability: Write(agent), scope_free: true }) is true:
        return invalid_scope with scope_kind = "host"                 // G9; an Agent never reaches this step with agent.open (step 2), an actor without Write(agent) is denied in step 4
 2b. if env.command is cmd:txn.apply:
        for i, child in children, in index order:
            r := authorize(state, env with command := child)          // steps 1 to 5 and G10 on the child envelope
            if r is Err(e): return e with its path prefixed by [i]    // the first refused child; for an Agent, denied with no path
        // The children are checked against the state that transition received, not against intermediate states.
        // Steps 3 to 5 then run for the envelope, and they pass whenever every child passes.
 3. reqs := required_permissions(&env.command, &state.session, &state.project)
    on error: if trust == Agent:
                  return denied                                       // no existence leak to an agent
              else return the error (PermissionError, capabilities.md §4.1)
 4. for p in reqs, in order:
        if has_right(trust, env.actor, entry, p) is false:
            return denied
 5. return Ok

denied := CommandError { code: err:permission.denied, path: [], details: none }
          The capability text and the path go to the AuthorizationDenied audit record (audit-and-secrets.md §2.1), not to the caller.

resolve_actor(state, actor):
  if state.session.permissions.actors has actor: (entry.trust, Some(entry))
  else if actor == "host": (Host, None)
  else if actor in {"user", "cli", "sdk"}: (Human, None)
  else if actor == "cli-unauthenticated": (None, None)
  else: (None, None)

has_right(trust, actor, entry, p):
  Host  -> true
  Human -> p.capability not in {HostClock, HostEffects, HostAudit}
           and not (actor in {"cli", "sdk"} and p.capability == HostUser)           // rulings-r1 R7.4; ADR-1017
  Agent -> exists g in entry.grants.keys with
              g.capability == p.capability
              and (p.scope_free  OR  covers(g.scope, p.target))
```

`has_right` as a definition (the three arms above; `covers` is the definition of capabilities.md §5.1; an `Agent` whose `entry` is absent holds nothing, capabilities.md §3.1):

```noema has_right
def has_right :: actor_trust -> actor_id -> option(actor_permissions) -> permission -> bool.
has_right(Trust, Actor, Entry, P) :=
    case(Trust, [ Host() => true
                , Human() => (\+ (capability(P) == HostClock() or capability(P) == HostEffects() or capability(P) == HostAudit()))
                             and (\+ ((Actor == "cli" or Actor == "sdk") and capability(P) == HostUser()))
                , Agent() => case(Entry, [ Some(E) => array.any(map.keys(grants(E)), G => capability(G) == capability(P) and (scope_free(P) or covers(scope(G), target(P))))
                                         , None() => false ]) ]).
```

Notes:

- `Permission.scope_free` is `true` for the commands of capabilities.md §4.4 and for `cmd:agent.open` (capabilities.md §4.2).
  A targetless query is never scope-free (§5 and capabilities.md §4.6).
- For `Host` and `Human`, step 4 always passes unless the capability is one of the three host capabilities that `Human`
  lacks, or the actor is `cli` or `sdk` and the capability is `host.user`. Their scope is not checked.
- The first failing permission in the order of `required_permissions` is reported (contracts §16), and for an `Agent` it is
  reported as `err:permission.denied` with no details (step 4).
- `DryRun` calls this function. A dry run cannot reveal what an execution would deny, because the dry run returns the same
  error as the execution.

Properties:

- `authorize` reads `state` and `env` only and has no effects. It allocates only the returned vectors.
- Complexity. For a transaction of at most `TXN_COMMANDS_MAX` = 4096 children (transition.md §4.2), each with at most
  `ID_FIELDS_MAX` = 8 identifier fields (the registry bound of capabilities.md §4.3), `R` is at most 4096 × 8 = 32,768
  permissions. The grant count `G` is at most 1,024. The cost is at most `R × G` = 33,554,432 covering tests. The PERF
  workload `WL-MCP` builds the 4096-child transaction and measures this path (performance/workloads.md).
- Lookups use `OrdMap` ordering; iteration order never affects the result.
- The same rules are emitted from their Noema definitions (ADR-0015). Agreement with Noema's reference machine on the
  fixtures of [tests.md](tests.md) is the test of this function.

### 4.1 Effect egress

```text
authorize_effects(state, env, effects):   // pure; transition calls it after the handler returns its effects and before commit,
                                          // in Execute and DryRun mode alike (ARCH transition.md §2)
 1. (trust, entry) := resolve_actor(state, env.actor)
 2. for e in effects, in list order:
        if e is PickFile, OpenExternal, or Clipboard(ClipboardRequest::Read(_)) (the only reading variant; platforms/types.md section 1,
           `ClipboardRequest::reads_clipboard`):    // requires host.user
            if has_right(trust, env.actor, entry, Permission{ capability: HostUser, scope_free: true }) is false:
                return denied
 3. return Ok
```

A refusal makes the whole command fail with `err:permission.denied`: `transition` returns `Err`, the state is unchanged,
no effect is returned, so the runner executes nothing, and an `AuthorizationDenied` record with the origin `EffectEgress` is written
(audit-and-secrets.md §2.1, §4.2 below). `host.user` is not a row of capabilities.md §4.2: the check is this function,
so the table stays one row per command. `user` passes through `has_right`; `cli`, `sdk`, `Agent` and `Bridge` are refused.

### 4.2 Denial record

```rust
/// Pure. The AuthorizationDenied record of a command envelope that transition refuses with err:permission.denied, or None
/// when it is not refused that way. Lives in eidovra-core, module authz (ADR-0130). The runtime calls it on the Err branch
/// of transition (architecture/runtime.md section 2, append_denial_audit) with the state that transition received, which
/// transition left unchanged.
pub fn denial_record(state: &AppState, env: &CommandEnvelope) -> Option<SecurityEvent>;

/// Pure. The same for a query envelope that query refuses with err:permission.denied (authorize_query). The runtime calls
/// it on the Err branch of query.
pub fn denial_query_record(state: &AppState, envelope: &QueryEnvelope) -> Option<SecurityEvent>;
```

```text
denial_record(state, env):
 1. if authorize(state, env) is Err with code err:permission.denied:
        if env.command is cmd:txn.apply:
            origin := TransactionChild
            child := the child of lowest index i whose envelope (env with command := children[i]) is refused by authorize
                     with err:permission.denied; the command of the record is children[i]'s command id
            when no child is refused alone, the refusal belongs to the transaction envelope: origin := Command and command := env.command
        else:
            origin := Command; command := env.command
        perms := required_permissions of that command (the child's, or env.command)
        p := the first Permission of perms for which has_right(trust, env.actor, entry, p) is false
        if no such p (the refusal came from steps 1, 2, 2a or G10 of authorize): p := the first Permission of perms, if any
        capability := Capability::text() of p's capability, or "" when perms is empty or required_permissions fails
        path_len := the number of PathSegment values of p.path, saturated at 65,535, or 0 when there is no p
 2. else if transition(state, env) is Err with code err:permission.denied:  // authorize passed, authorize_effects refused
        origin := EffectEgress; command := env.command; capability := "host.user"; path_len := 0
 3. else return None
 4. return Some(SecurityEvent::AuthorizationDenied { command, capability, path_len, origin })

denial_query_record(state, envelope):
 1. if authorize_query(state, envelope) is Err with code err:permission.denied:
        origin := Query; command := the qry: id of envelope.request
        p := the first Permission of query_permissions(request) that the actor lacks, else the first of them, else none
        capability and path_len as in step 1 of denial_record
        return Some(AuthorizationDenied { command, capability, path_len, origin })
 2. return None
```

Rules of this section:

- Only `err:permission.denied` is an `AuthorizationDenied` record. The other answers of authorize (`err:permission.invalid_scope`)
  and of authorize_query are returned to the caller with their details, as steps 2a and 3 of §4 and §5
  state, and are not produced by these functions.
- The functions answer from the state alone and call no effect. They re-evaluate `authorize`, `transition` (which calls
  `authorize_effects` after the handler) and `authorize_query`, so the answer is the answer of the refusal they describe.
  A refusal and its record cannot disagree, because both come from one state.
- One refusal gives one record, whatever its origin (AC-SEC-028.4). The record is written before the reply (audit-and-secrets.md A5, A7).

## 5. Query authorization

```rust
/// Pure. Called by query as its first step, before any read (ARCH queries.md §1; ADR-1018). The host edge does not call it.
pub fn authorize_query(state: &AppState, envelope: &QueryEnvelope) -> Result<(), QueryError>;
```

```text
authorize_query(state, envelope):      // envelope = QueryEnvelope { actor, request }
 1. (trust, entry) := resolve_actor(state, envelope.actor)
    if trust is None or envelope.actor == "bootstrap": return denied
 2. if request is qry:permission.actor and its actor argument == envelope.actor: return Ok     // own actor, any caller
 3. reqs := query_permissions(request, state)                    // capabilities.md §4.6
    if reqs is targetless:
        if trust == Agent and the agent holds a grant of Read(ns) for the request's namespace:
            return err:permission.invalid_scope with missing = "document"
        if trust == Agent: return denied
    on other errors of query_permissions: if trust == Agent: return denied, else return the error
 4. for p in reqs: if has_right(trust, envelope.actor, entry, p) is false: return denied
 5. return Ok
```

A refusal returns the `err:permission.*` code as a `QueryError`, and `query` evaluates nothing. Each refusal carries
no details for an `Agent` caller, except the `missing = "document"` form of step 3, which names no data.

## 6. Interfaces

| Function | Input | Output |
|---|---|---|
| `authorize` | `&AppState`, `&CommandEnvelope` | `Ok(())` or `CommandError` (permission code) |
| `authorize_effects` | `&AppState`, `&CommandEnvelope`, `&[Effect]` | `Ok(())` or `CommandError` (`err:permission.denied`) |
| `authorize_query` | `&AppState`, `&QueryEnvelope` | `Ok(())` or `QueryError` (permission code) |
| `scope_covers`, `covers` | scopes and targets | `bool` (capabilities.md §5) |
| `denial_record`, `denial_query_record` | `&AppState` and the refused envelope | `Option<SecurityEvent>`, the `AuthorizationDenied` record or `None` (§4.2) |

## 7. Acceptance criteria added in round 2

These criteria verify rules G2(d), G8, G9, §3 and §5 and the actor rules of ADR-1017 and ADR-1018. Their tests are in [tests.md](tests.md).

#### AC-SEC-002.4 — An unauthorized caller learns nothing
- **Criterion:** For 10,000 generated envelopes and 2,000 generated queries from an `Agent` without the required permission, each naming (a) another actor's command id, (b) a document that is open, (c) a document that is not open, or (d) an identifier of an absent entity in a payload field other than the `ScopeArg` of `cmd:agent.open`, the result is `err:permission.denied` with no path and no details in 12,000 of 12,000 cases; the result for (b) and (c) is identical, and the result for (a) and (d) is identical to the result for an absent identifier. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(authz.failing_permission(state(P), envelope(P)) \== None())
        => (holds(transition(state(P), envelope(P)) == Err("permission.denied")
                  and error_path(transition(state(P), envelope(P))) == []
                  and error_details(transition(state(P), envelope(P))) == None())
            & holds(transition(state(P), envelope(P)) == transition(state(P), authz.counterpart(state(P), envelope(P))))))
    & all(Q, query_case,
        holds(authz.failing_permission(state(Q), envelope(Q)) \== None())
        => (holds(query(state(Q), envelope(Q)) == Err("permission.denied")
                  and error_path(query(state(Q), envelope(Q))) == []
                  and error_details(query(state(Q), envelope(Q))) == None())
            & holds(query(state(Q), envelope(Q)) == query(state(Q), authz.counterpart(state(Q), envelope(Q)))))).
evidence := [sampled(gen.AgentEnvelopeCase, 10000), sampled(gen.AgentQueryCase, 2000)].
```

#### AC-SEC-002.5 — Denials carry no capability text, and the audit record does
- **Criterion:** For 1,000 generated denied envelopes, the error returned to the caller has no path and no details in 1,000 of 1,000 cases; the security audit record of the same refusal is an `AuthorizationDenied` record naming the command and the capability text in 1,000 of 1,000 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [DeniedEnvelopes(1000)].
do := [send_each, read_audit_record_of_each].
expect := [array.len(results) == 1000, array.all(error_paths, Same([])), array.all(error_details, Same(None())), array.all(audit_variants, Same("AuthorizationDenied")), audit_command_and_capability_fields == command_and_capability_text_of_envelopes].
```

#### AC-SEC-028.4 — One denial record per refusal, for each origin

- **Criterion:** For 2,000 generated envelopes and queries that are refused with `err:permission.denied`, 500 each with origin `Command`, `TransactionChild`, `EffectEgress` and `Query` (grants.md section 4.2), `denial_record` or `denial_query_record` returns exactly one `AuthorizationDenied` record whose `origin` is the constructed origin, whose `capability` is the canonical text of the failing permission (`host.user` for `EffectEgress`) and whose `path_len` is the segment count of that permission's path, in 100% of refusals. For 2,000 generated accepted envelopes and queries both functions return `None`, in 100% of calls. Each call leaves the `ContentHash` of the state unchanged, in 100% of calls. Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, request_case,
        (holds(authz.failing_permission(state(P), request(P))  \== None())
            => holds(authz.denial_of(state(P), request(P)) \== None()
                     and origin(authz.denial_of(state(P), request(P))) == denial_origin(P)
                     and capability(authz.denial_of(state(P), request(P))) == capability.text(authz.failing_permission(state(P), request(P)))
                     and path_len(authz.denial_of(state(P), request(P))) == array.len(permission.path(authz.failing_permission(state(P), request(P))))))
        & holds(state_hash(runtime.state_after(state(P), request(P))) == state_hash(state(P))))
    & all(P, request_case,
        (holds(authz.failing_permission(state(P), request(P)) == None())
            => holds(authz.denial_of(state(P), request(P)) == None()))
        & holds(state_hash(runtime.state_after(state(P), request(P))) == state_hash(state(P)))).
evidence := [sampled(gen.RequestCase(Refused()), 2000), sampled(gen.RequestCase(Accepted()), 2000)].
```

#### AC-SEC-004.4 — The benchmark tool crate is not a connection
- **Criterion:** For 100 generated benchmark runs of the `eidovra-bench` crate, each run that reads a clock submits zero `CommandEnvelope` and zero `QueryEnvelope` values, makes zero calls to `authorize` or `authorize_query`, and holds zero `Capability` values, in 100 of 100 cases. The dependency graph of `eidovra-bench` contains no edge to `eidovra-security` and no edge to the connection code, the crates `eidovra-runtime` and `eidovra-mcp-host` (crate-graph.md section 10), checked over the crate graph (zero matches). `host.clock` is held by no actor except `Host` (zero exceptions).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, bench_run,
        holds(bench.reads_clock(R))
        => holds(bench.count(R, Submitted("CommandEnvelope")) == 0 and bench.count(R, Submitted("QueryEnvelope")) == 0
                 and bench.count(R, Calls("authorize")) == 0 and bench.count(R, Calls("authorize_query")) == 0
                 and bench.count(R, Holds("Capability")) == 0))
    & holds(array.all(["eidovra-security", "eidovra-runtime", "eidovra-mcp-host"], D => (\+ arch.normal_dependency("eidovra-bench", D))))
    & all(S, app_state, all(A, actor_id,
        holds(has_right(trust(resolve_actor(S, A)), A, entry(resolve_actor(S, A)), Permission(HostClock(), true)))
        => holds(trust(resolve_actor(S, A)) == Host()))).
evidence := [sampled(gen.BenchRun, 100), static("crate graph of eidovra-bench: edges to eidovra-security, eidovra-runtime and eidovra-mcp-host"), universal].
```

#### AC-SEC-004.3 — CLI and SDK actors hold no host capability
- **Criterion:** For each of the 4 `host.*` capabilities and each of the actors `cli` and `sdk`, `has_right` is false in 100 of 100 generated checks; for the actor `user`, `has_right` for `host.user` is true in 100 of 100 checks. A `cmd:effect.result` from `cli` is refused with `err:permission.denied` in 100 of 100 cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(H, host_capability, all(A, cli_or_sdk_actor, holds(has_right(Human(), A, None(), Permission(H, true)) == false)))
    & holds(has_right(Human(), "user", None(), Permission(HostUser(), true)) == true)
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied"))).
evidence := [exhaustive, concrete, sampled(gen.EffectResultFromCliCase, 100)].
```

#### AC-SEC-005.4 — Opening installs grants in its own transition
- **Criterion:** For 200 successful `cmd:agent.open` commands, the child session holds exactly its requested grants at the child scope after the one transition, in 200 of 200 cases. For 200 refused openings, neither a session nor any grant of the requested child exists afterwards, in 200 of 200 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Commands(200, "cmd:agent.open", Ok()), Commands(200, "cmd:agent.open", Refused())].
do := [send_each].
expect := [array.len(accepted_openings) == 200, granted_of_child_sessions == requested_grants_at_child_scope, array.len(refused_openings) == 200, sessions_of_refused_children == [], grants_of_refused_children == []].
```

#### AC-SEC-005.5 — Child scope rules
- **Criterion:** For 100 `cmd:agent.open` commands without a `ScopeArg`, payload decoding refuses each with `err:app.invalid_payload` in 100 of 100 cases. For 100 commands from an `Agent` with a `Host` `ScopeArg`, whether it holds `Write(agent)` at some scope or not, the result is `err:permission.denied` in 100 of 100 cases (G2(d)); and 100 `cmd:agent.open` commands from the bootstrap connection with a `Host` `ScopeArg` return `err:permission.invalid_scope` with `scope_kind = "host"` in 100 of 100 cases. For 100 commands from an `Agent` naming a project that is absent, the result is `err:permission.denied` in 100 of 100 cases, the same as for a present project, so the answer reveals nothing about existence. For the same 100 commands from `user`, the result is `err:permission.invalid_scope` in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("app.invalid_payload")))
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied")))
    & all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.invalid_scope")
              and error_detail(transition(state(P), envelope(P)), "scope_kind") == "host"))
    & all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and transition(state(P), envelope(P)) == transition(state(P), envelope.with_present_project(state(P), envelope(P)))))
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.invalid_scope"))).
evidence := [sampled(gen.OpenCase("any", "missing"), 100), sampled(gen.OpenCase("Agent", "host"), 100), sampled(gen.OpenCase("bootstrap", "host"), 100), sampled(gen.OpenCase("Agent", "absent_project"), 100), sampled(gen.OpenCase("user", "absent_project"), 100)].
```

#### AC-SEC-005.6 — Transaction children are authorized one by one
- **Criterion:** For 1,000 generated `cmd:txn.apply` envelopes from an `Agent` whose children are drawn from four kinds (a `permission.grant` child; an `agent.open` child with `Host` scope; an `agent.open` child with a project scope; a child whose payload has `confirmed = true`), and that otherwise hold `Write(permission)` at a covering scope or the `author` profile, the result is the code and the `path` that the same child gives as a top-level command, in 1,000 of 1,000 cases; for an `Agent` that is `err:permission.denied` with no `path`, because the denial of an `Agent` carries no path (§4 step 2b: the first refused child, "for an Agent, denied with no path"; AC-SEC-002.4). A transaction whose children are all admitted is admitted in 100 of 100 such cases, and its state equals the sequential result of its children. A refused transaction changes no state in 1,000 of 1,000 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(error_code(transition(state(P), envelope(P)))
              == error_code(transition(state(P), authz.child_envelope(envelope(P), authz.first_refused_child(state(P), envelope(P)))))
              and error_path(transition(state(P), envelope(P)))
                  == error_path(transition(state(P), authz.child_envelope(envelope(P), authz.first_refused_child(state(P), envelope(P)))))
              and array.len(error_path(transition(state(P), envelope(P)))) == 0))
    & all(P, envelope_case,
        holds(authorize(state(P), envelope(P)) == Ok()
              and runtime.state_after(state(P), envelope(P)) == txn.sequential_state(state(P), envelope(P))))
    & all(P, envelope_case,
        holds(is_err(transition(state(P), envelope(P)))) => holds(runtime.state_after(state(P), envelope(P)) == state(P))).
evidence := [sampled(gen.AgentTxnCase, 1000), sampled(gen.AdmittedTxnCase, 100), sampled(gen.AgentTxnCase, 1000)].
```

#### AC-SEC-005.7 — Targetless permission and job commands are refused to agents
- **Criterion:** For 500 generated envelopes from an `Agent` holding `Write(permission)` at every scope, each naming `cmd:permission.revoke_all` with any `ActorId`, and 500 each from an `Agent` holding `Write(job)` at every scope naming `cmd:job.progress` and `cmd:job.cancel` for a job of another actor (1,500 envelopes in all), every result is `err:permission.denied` with no path in 1,500 of 1,500 cases, and the state is unchanged. The same envelopes from `Host` are admitted when the job exists, and from `Human` `cmd:job.cancel` is admitted in 100 of 100 cases while `cmd:job.progress` is refused with `err:permission.denied`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, targetless_command, all(P, agent_targetless_case,
        holds(transition(state(P), authz.targetless_envelope(K, P)) == Err("permission.denied")
              and array.len(error_path(transition(state(P), authz.targetless_envelope(K, P)))) == 0
              and runtime.state_after(state(P), authz.targetless_envelope(K, P)) == state(P))))
    & all(K, targetless_command, all(P, host_targetless_case,
        holds(K == RevokeAll() or job.exists(state(P), authz.targeted_job(authz.targetless_envelope(K, P))))
        => holds(is_ok(transition(state(P), authz.targetless_envelope(K, P))))))
    & all(P, human_job_case, holds(is_ok(transition(state(P), envelope(P)))))
    & all(P, human_job_case, holds(transition(state(P), envelope(P)) == Err("permission.denied"))).
evidence := [sampled_each(gen.AgentTargetlessCase, 500), sampled_each(gen.HostTargetlessCase, 500), sampled(gen.HumanJobCase(JobCancel()), 100), sampled(gen.HumanJobCase(JobProgress()), 100)].
```
