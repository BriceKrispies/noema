# Capability requirements

Owner: SEC. Index: [index.md](index.md). The requirements of the capability model of [capabilities.md](capabilities.md) §1 to §9.
Each requirement names its acceptance criteria and their verification method (identifiers.md §4).


### REQ-SEC-003 — Scopes bound agent writes to their branch
- **Statement:** A grant covers a command only when every identifier of the command resolves to a target inside the grant's scope, so a Branch grant never covers another document or branch, including through an identifier that names an entity of another document.
- **Priority:** must

#### AC-SEC-003.1 — Branch containment matrix
- **Criterion:** Over the universe of 3 projects, 3 documents and 3 branches, the 40 scopes (`Host`, 3 `Project`, 9 `Document`, 27 `Branch`) and the 28 targets (27 fully resolved and the all-`None` target) give 1,120 pairs. For each pair `covers(scope, target)` equals the containment relation of §5.1 computed independently; zero deviations. An agent with `Write(layer)` at `Branch(d, agent/a)` is refused on branch `main` of `d` in 100 of 100 generated cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, universe_scope, all(T, universe_target, holds(covers(S, T) == scope.contains(S, T))))
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied"))).
evidence := [exhaustive, sampled(gen.WriteLayerOnMainCase, 100)].
```

#### AC-SEC-003.3 — Target fields are complete
- **Criterion:** For every command of the registry, the target fields derived by the type-directed rule of §4.3 equal the set of identifier-typed fields of its payload type, in 100 % of commands (zero differences); a command that gains an identifier field without a regenerated registry fails the check.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, command, holds(registry.target_fields(C) == payload.identifier_fields(payload_type(C)))).
evidence := static("registry test TEST-SEC-042: the target fields the registry generates by the type-directed rule of capabilities.md section 4.3 against the identifier-typed fields of every command payload type").
```

#### AC-SEC-003.2 — Cross-document identifier refused
- **Criterion:** For 100 generated commands from an agent holding `Write(layer)` at `Branch(d, agent/a)`, whose payload names a layer of document `e` (`e` ≠ `d`, the layer's document open or not), every command returns `err:permission.denied` and changes no state; 100 of 100 refused. A command naming only a layer of `d` on `agent/a` is admitted in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and runtime.state_after(state(P), envelope(P)) == state(P)))
    & all(P, envelope_case, holds(authorize(state(P), envelope(P)) == Ok())).
evidence := [sampled(gen.ForeignDocumentLayerCase, 100), sampled(gen.OwnBranchLayerCase, 100)].
```

#### AC-SEC-003.4 — A named branch is its own target
- **Criterion:** For 500 generated commands from an agent holding `BranchPromote`, or `BranchMerge` together with `Write(branch)`, at `Branch(p, d, agent/a)`, whose payload names destination branch `main` of `d` (`cmd:branch.fast_forward`, `cmd:branch.merge`), every command returns `err:permission.denied` and changes no state, in 500 of 500 cases; the same agent naming `agent/a` as destination is admitted in 100 of 100 cases. For 500 commands from an agent holding `BranchPromote` at `Document(p, d)` that name a branch of another document `e`, each returns `err:permission.denied` in 500 of 500 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and runtime.state_after(state(P), envelope(P)) == state(P)))
    & all(P, envelope_case, holds(authorize(state(P), envelope(P)) == Ok()))
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied"))).
evidence := [sampled(gen.MainDestinationCase, 500), sampled(gen.OwnBranchDestinationCase, 100), sampled(gen.ForeignDocumentBranchCase, 500)].
```

### REQ-SEC-006 — Queries are authorized as data by query
- **Statement:** `query`, inside the core, calls `authorize_query` on the `QueryEnvelope { actor, request }` before it reads (rulings-r1 R2.2), as `transition` does for commands; a query whose required read permission the envelope's actor lacks is never evaluated, and a query with no target is never answered for an agent. The host edge may refuse a query early (MCP tool-generation.md §5, step 8) only with the decision `authorize_query` gives for that envelope.
- **Priority:** must

#### AC-SEC-006.1 — Unauthorized queries never evaluate
- **Criterion:** For 2,000 generated (actor, query) pairs, a query denied by `authorize_query` is never passed to `query` (checked with a counting wrapper), and every permitted query is passed exactly once. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Pairs(2000, ActorAndQuery()), CountingWrapper(query)].
do := [send_each].
expect := [array.all(query_calls_of_pairs_denied_by_authorize_query, Same(0)), array.all(query_calls_of_pairs_permitted_by_authorize_query, Same(1))].
```

#### AC-SEC-006.2 — Document-less queries are refused
- **Criterion:** A reader with `Read(layer)` at `Document(p, d)` issues 2,000 list queries of the layer namespace (PXL) without a `document` argument, and 1,000 get queries of the same namespace naming a layer of document `e`; all 3,000 are refused with `err:permission.invalid_scope` or `err:permission.denied`, the result contains no entity of any document but `d`, and 0 results are returned. The same reader's query with `document = d` returns the layers of `d` in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Reader(Read("layer"), Document("p", "d")), Queries(2000, "list", "layer", WithoutArgument("document")), Queries(1000, "get", "layer", NamingLayerOf("e")), Queries(100, "list", "layer", WithArgument("document", "d"))].
do := [send_each].
expect := [array.len(refused_list_and_get_queries) == 3000, array.all(codes_of_list_and_get_queries, OneOf(["permission.invalid_scope", "permission.denied"])), entities_of_documents_other_than_d == [], array.len(results_of_list_and_get_queries) == 0, array.len(layers_returned_with_document_d) == 100, array.all(layers_returned_with_document_d, Same(layers_of_document_d))].
```

#### AC-SEC-006.3 — Other actors' grants are not readable by authors
- **Criterion:** For 500 generated `qry:permission.actor` queries by an agent holding profile `author` (and no `Read(permission)`) naming another actor, each returns `err:permission.denied` in 500 of 500 cases; the same agent querying its own actor succeeds in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Agent(Profile("author"), Without(Read("permission"))), Queries(500, "qry:permission.actor", NamingOtherActor()), Queries(100, "qry:permission.actor", NamingOwnActor())].
do := [send_each].
expect := [array.len(codes_of_other_actor_queries) == 500, array.all(codes_of_other_actor_queries, Same(Err("permission.denied"))), array.len(succeeded_own_actor_queries) == 100].
```

### REQ-SEC-001 — Least privilege by default
- **Statement:** A newly opened agent session holds exactly the capabilities of its requested profile intersected with the policy, and no capability outside that set, including `host.*` capabilities, `Write(permission)` and `Read(permission)`.
- **Priority:** must

#### AC-SEC-001.1 — Default agent holds nothing
- **Criterion:** For 1,000 random requested capability sets drawn from `U`, which the host ignores (the payload of `cmd:agent.open` names a policy profile and no capability list, grants.md G8b), an agent opened with the policy profile `author` holds exactly the capabilities of `author` (§9) at its scope, whatever set is requested; "no profile" is a policy profile with an empty capability set, and an agent opened with it has empty `grants`. Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, agent_open_case,
        (holds(profile(envelope(C)) == "author")
         => holds(granted(agent.opened_session(runtime.state_after(state(C), envelope(C)), envelope(C)))
                  == policy.profile_capabilities(state(C), "author")
                  and agent.session_scope(agent.opened_session(runtime.state_after(state(C), envelope(C)), envelope(C)))
                      == scope(envelope(C))))
        & (holds(array.len(policy.profile_capabilities(state(C), profile(envelope(C)))) == 0)
           => holds(array.len(granted(agent.opened_session(runtime.state_after(state(C), envelope(C)), envelope(C)))) == 0))).
evidence := sampled(gen.AgentOpenCase, 1000).
```

### REQ-SEC-002 — Every command is authorized in transition
- **Statement:** `transition` calls `authorize` for every envelope in `Execute` and `DryRun` mode as its first step after payload decoding, before envelope validation and dispatch, and an unauthorized envelope returns `err:permission.denied` with the state unchanged.
- **Priority:** must

#### AC-SEC-002.1 — Authorization precedes dispatch
- **Criterion:** For 10,000 random (state, envelope) pairs where the actor lacks the required permission, `transition` returns `err:permission.denied` and the state hash is unchanged in 10,000 of 10,000 cases; in 0 cases does a handler run (verified by a handler-call counter). Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(authz.failing_permission(state(P), envelope(P)) \== None())
        => holds(transition(state(P), envelope(P)) == Err("permission.denied")
                 and state_hash(runtime.state_after(state(P), envelope(P))) == state_hash(state(P))
                 and transition.handler_calls(state(P), envelope(P)) == 0)).
evidence := sampled(gen.UnauthorizedEnvelopeCase, 10000).
```

#### AC-SEC-002.2 — Dry run is equally checked
- **Criterion:** For 5,000 random (state, envelope) pairs, `ExecutionMode::DryRun` and `ExecutionMode::Execute` return the same `Ok`/`Err` classification; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(is_ok(transition(state(P), envelope.with_mode(envelope(P), DryRun())))
              == is_ok(transition(state(P), envelope.with_mode(envelope(P), Execute()))))).
evidence := sampled(gen.EnvelopeCase, 5000).
```

#### AC-SEC-002.3 — The permission query agrees with the edge check
- **Criterion:** For 1,000 generated targets and capabilities and each trust class, the `decision` of `qry:permission.check` equals the decision of `authorize_query` for the same actor, capability and target; zero disagreements.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, permission_check_case, all(T, trust_class,
        holds(allowed(qry:permission.check(actor_of_class(state(Q), T), capability(Q), document(Q), branch(Q), state(Q)))
              == (authorize_query(state(Q), authz.target_probe(actor_of_class(state(Q), T), capability(Q), document(Q), branch(Q))) == Ok())))).
evidence := sampled(gen.PermissionCheckCase, 1000).
```

### REQ-SEC-004 — Host capabilities are reachable only by the host
- **Statement:** `host.clock`, `host.effects` and `host.audit` are never held by an actor of trust `Agent` or `Human`, no `host.*` capability is held by the `cli` or `sdk` actor (ADR-1017), and no `host.*` capability is ever granted: `permission.grant` refuses its text.
- **Priority:** must

#### AC-SEC-004.1 — Host-only refusal
- **Criterion:** For 500 generated grant attempts of each `host.*` capability to `Agent` and `Human` actors, every attempt returns `err:permission.invalid_capability` and `grants` is unchanged; zero exceptions. A `cmd:app.tick` from a `Human` actor is refused in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [GrantAttempts(PerCapability(500), [HostClock(), HostEffects(), HostAudit(), HostUser()], [Agent(), Human()]), Commands(100, "cmd:app.tick", Human())].
do := [send_each].
expect := [array.all(codes_of_grant_attempts, Same(Err("permission.invalid_capability"))), grants_after == grants_before, array.len(refused_app_tick_commands) == 100].
```

#### AC-SEC-004.2 — Base actors take no grants
- **Criterion:** For 100 generated `permission.grant` commands naming `user` or `host` as the actor, every command returns `err:permission.actor_is_base` and changes no state, in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Commands(100, "cmd:permission.grant", NamingActor(["user", "host"]))].
do := [send_each].
expect := [array.len(codes_of_commands) == 100, array.all(codes_of_commands, Same(Err("permission.actor_is_base"))), state_hashes_after == state_hashes_before].
```

### REQ-SEC-005 — No privilege escalation through permission commands
- **Statement:** An agent never grants, applies a profile, changes the policy or opens an agent session, so no capability set is created at run time except from base rights and the validated policy; and no actor revokes outside its covering scope.
- **Priority:** must

#### AC-SEC-005.1 — Agent grants refused
- **Criterion:** For 1,000 generated `permission.grant`, `permission.apply_profile` and `permission.set_policy` commands by an `Agent` actor, with and without `Write(permission)` at any scope, every command returns `err:permission.denied` and no grant is added. Zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and permission.grant_count(runtime.state_after(state(P), envelope(P))) =< permission.grant_count(state(P)))).
evidence := sampled(gen.AgentPermissionCommandCase, 1000).
```

#### AC-SEC-005.2 — An agent cannot open a session
- **Criterion:** For 1,000 generated `cmd:agent.open` commands from an `Agent` actor, with and without `Write(agent)` at any scope and with any child scope (a `Branch`-scoped opener requesting a `Document`-scoped child included), the command returns `err:permission.denied` in 1,000 of 1,000 cases and no session is created. For 100 `cmd:agent.open` commands from `user` and from the bootstrap connection with a profile of the policy, the session is created with exactly the capabilities of the profile in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and agent.session_count(runtime.state_after(state(P), envelope(P))) == agent.session_count(state(P))))
    & all(P, envelope_case,
        holds(is_ok(transition(state(P), envelope(P)))
              and granted(agent.opened_session(runtime.state_after(state(P), envelope(P)), envelope(P)))
                  == policy.profile_capabilities(state(P), profile(envelope(P))))).
evidence := [sampled(gen.OpenCase("Agent", "any"), 1000), sampled(gen.OpenCase("user_or_bootstrap", "project"), 100)].
```

#### AC-SEC-005.3 — Revoke outside the covering scope refused
- **Criterion:** An agent holding `Write(permission)` at `Branch(p, d, b)` revoking a grant at `Document(p, d)` or at `Host`, or revoking all grants of an actor, is refused with `err:permission.denied` in 300 of 300 cases; the same agent revoking a grant at `Branch(p, d, b)` succeeds in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied")))
    & all(P, envelope_case, holds(is_ok(transition(state(P), envelope(P))))).
evidence := [sampled(gen.OutsideScopeRevokeCase, 300), sampled(gen.BranchScopeRevokeCase, 100)].
```

### REQ-SEC-007 — Human-only effects are refused for agents
- **Statement:** An effect that requires `host.user` (file pick, external open, clipboard read) produced by an envelope whose actor lacks `host.user` (`Agent`, `Bridge`, `cli`, `sdk`) makes `transition` return `err:permission.denied` with the state unchanged and no effect returned (grants.md §4.1); the same effect produced by the `user` actor is executed.
- **Priority:** must

#### AC-SEC-007.1 — Effect egress gate
- **Criterion:** For 300 generated envelopes from `Agent` actors that produce `PickFile`, `OpenExternal` and clipboard-read effects, `transition` returns `err:permission.denied` in 300 of 300 cases, the state hash is unchanged in 300 of 300 cases, and the returned effect list is empty in 300 of 300 cases, so the effect runner executes zero of them.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Envelopes(300, Agent(), [PickFile(), OpenExternal(), Clipboard(Read())])].
do := [transition, run_effect_runner].
expect := [array.len(results) == 300, array.all(results, Same(Err("permission.denied"))), state_hashes_after == state_hashes_before, array.all(returned_effect_lists, Same([])), executed_effects == 0].
```

#### AC-SEC-007.2 — Human effects execute
- **Criterion:** For 100 generated envelopes from the `user` actor producing `PickFile`, `OpenExternal` and clipboard-read effects, the effect runner executes each in 100 of 100 cases, and the same envelopes from the `cli` actor are refused with `err:permission.denied` in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Envelopes(100, "user", [PickFile(), OpenExternal(), Clipboard(Read())]), Envelopes(100, "cli", [PickFile(), OpenExternal(), Clipboard(Read())])].
do := [transition, run_effect_runner].
expect := [array.len(executed_by_runner_of_user_envelopes) == 100, array.all(executed_by_runner_of_user_envelopes, Same(true)), array.len(results_of_cli_envelopes) == 100, array.all(results_of_cli_envelopes, Same(Err("permission.denied")))].
```
