# SEC — Security and capability isolation

Owner: SEC (area code `SEC`, identifier range `REQ-SEC-001`–`999`, ADR range `1000`–`1049`, command and query namespace `permission`).
Binding inputs: [contracts.md](../architecture/contracts.md) (highest authority), [identifiers.md](../traceability/identifiers.md),
[rulings-r1.md](../architecture/rulings-r1.md) (R1 to R8), ADR-0003, ADR-0005, ADR-0006, ADR-0007, ADR-0010, ADR-0012, ADR-0013,
ADR-0015 (core emitted from Noema definitions) and ADR-0016 (integer pixel pipeline, on which SEC does not depend); the ARCH command, transition and runtime model; the MCP
security and hosting documents; brief §2, §15 and §17.

Files:

| File | Contents |
|---|---|
| [capabilities.md](capabilities.md) | Capability, grant, scope, actors and connection kinds, base rights, required permissions and target resolution of every command and query, profiles |
| [capability-requirements.md](capability-requirements.md) | Requirements REQ-SEC-001 to REQ-SEC-007 of the capability model, with their acceptance criteria |
| [grants.md](grants.md) | Grant rules G1 to G9, the state and revision rule, the `authorize` and `authorize_query` algorithms, the round-2 acceptance criteria |
| [permission-commands.md](permission-commands.md) | `permission.*` commands and queries, scope argument, error catalogue with HTTP statuses, REQ-SEC-008, REQ-SEC-009, REQ-SEC-038 and REQ-SEC-039 |
| [host-hardening.md](host-hardening.md) | Loopback listener, Host and Origin rules, tokens and their carriage, CLI credential, connection actors, bridge state and replay protection, edge deadlines |
| [filesystem-scope.md](filesystem-scope.md) | Roots, the text stage and the metadata stage of containment, link, hard-link and reserved-name rules, browser file access |
| [resource-limits.md](resource-limits.md) | Ceilings, fuel rules, parser charges, session ceilings, edge size limits, mapping of refusals to owner codes |
| [untrusted-input.md](untrusted-input.md) | Untrusted inputs U1 to U14, parser rules, malicious-file rules, fuzz targets and campaign sizes |
| [audit-and-secrets.md](audit-and-secrets.md) | Secret inventory, redaction, audit record, hash chain, rotation, flush and commit order |
| [supply-chain-and-wasm.md](supply-chain-and-wasm.md) | cargo-deny and cargo-vet policy, unsafe policy, CSP, wasm and native process properties |
| [threat-model.md](threat-model.md) | Assets, trust levels, boundaries, threats TH-01 to TH-23, residual risks, assumptions, free-text marking |
| [tests.md](tests.md) | TEST-SEC identifiers and their verifications |
| [_interfaces.md](_interfaces.md) | What SEC consumes and provides, and contract issues |

The decisions of this area are [ADR-1000](../decisions/ADR-1000.md) to [ADR-1018](../decisions/ADR-1018.md).

## 1. Purpose

SEC makes the application safe to operate with several principals at once: the human user, the host process, CLI runs, MCP
agents with limited trust, browser pages reached through the local host, and files whose content is untrusted. It defines what
each principal may do (capabilities at scopes), where the check is made (inside `transition` for commands, at the host edge for
queries), how the local network surface is hardened, how files outside the project are protected, and how untrusted bytes are
bounded. Its deliverable is rules that an implementation can test, with the outcome of each rule named.

## 2. Scope

In scope: the capability model; the authorization function and its required-permission table; the `permission` namespace; the
host's loopback listener, Host and Origin checks, token lifecycle and carriage, CLI credential, connection actors and bridge
replay rules; the containment of file paths for exports and roots; numeric ceilings and fuel for untrusted input;
fuzz requirements; the audit chain and secret handling; dependency policy; unsafe code policy; the browser sandbox properties and
the native process properties; the threat model.

Out of scope: the wire format of MCP frames and tools (MCP); the format layouts of pixel editor, PNG, GIF and the store (ASE, DATA,
PER); the working limits of each owner (each owner, against the ceilings here); the UI surfaces of grants (UI, read-only); the
platform toolchain pins and the bootstrap files (PLAT); verification infrastructure and fuzz harness code (VER).

## 3. Responsibilities

1. Define `Capability`, `CapabilityGrant`, `Permission`, `PermissionState`, the trust classes and the connection kinds (capabilities.md §2, §3).
2. Define `required_permissions` for every command pattern and query pattern, including target resolution from identifiers (capabilities.md §4).
3. Define `authorize` and `authorize_query` as pure functions, and the grant rules G1 to G9 (grants.md).
4. Own the `permission` namespace, its commands, queries and error codes (permission-commands.md).
5. Define the edge rules for the loopback listener, Host and Origin, content type, tokens, the CLI credential, connection actors and bridge sequencing (host-hardening.md).
6. Define containment of every file path and the reserved-name, link and race rules (filesystem-scope.md).
7. Define the ceilings, fuel rules, parser charges and edge size limits, and the refusal code of each owner (resource-limits.md).
8. Define parser rules, malicious-file rules and the fuzz campaigns (untrusted-input.md).
9. Define the secret inventory, redaction, the audit chain, its rotation and commit order (audit-and-secrets.md).
10. Define the dependency, unsafe-code, browser and process properties (supply-chain-and-wasm.md).

## 4. Explicit non-responsibilities

- SEC does not define domain commands, their payloads or their effects. Each command's owner defines them; SEC only states the right the command needs.
- SEC does not prompt a human for consent. Version 1 consent is configuration (profiles, manual grants by the human actor). An interactive grant prompt is a backlog item, not behaviour.
- SEC does not define MCP frames, tool names, the agent session record or `AuditEntry`; MCP owns them and SEC refers to them.
- SEC does not decide what a document may contain beyond the safety rules of untrusted-input.md; validation of values belongs to DATA.
- SEC does not encrypt the local transport and does not authenticate the audit chain (ADR-1005 and ADR-1015 record both as accepted risks).

## 5. Dependencies

| Area | Used for |
|---|---|
| ARCH | `ActorId`, `CommandEnvelope`, `Command`, `CommandError`, `ErrorDetails`, `SessionState`, transition checks, `Effect`, `LogRecord`, the runtime edge, `err:app.internal` |
| DATA | `Id`, canonical encoding (`BLAKE3`, postcard), `MAX_OBJECT_BYTES`, `MAX_COMMAND_PAYLOAD_BYTES`, `MAX_DECODE_DEPTH`, `deny_unknown_fields` |
| PER | `BranchId`, `project_of`, `owner_of`, branch names, revisions for the statement that permission changes write none, the store recovery requirements of TH-21 to TH-22 |
| MCP | `AgentSession`, `AuditEntry`, bearer and pairing token text formats, frame size limit, `agent.open` and `agent.close` |
| ASE, EXP, SYN | Owners of the codes that refusals of their formats return (resource-limits.md §5); SYN source ceiling |
| PLAT | Discovery, credential and audit directories, ACL and mode rules, browser CSP delivery, import list |
| PERF | `DERIVED_BUDGET_BROWSER` and `DERIVED_BUDGET_NATIVE`, `WL-MCP` |
| VER | Fuzz and conformance harnesses; the gate |
| UI | Read-only display of grants; preferences file that holds the policy |

## 6. Data structures

Defined with `type:` headings in the files of §1 of this index: `Namespace`, `Capability`, `GrantScope`, `CapabilityGrant`,
`CommandTarget`, `Permission`, `ActorTrust`, `ConnectionKind`, `GrantSource`, `ActorPermissions`, `ProfileName`, `GrantPolicy`,
`PermissionState` (capabilities.md); `ScopeArg`, `ScopeRecord` (permission-commands.md); `TokenKind`, `TokenExpiry`,
`TokenRecord`, `Origin`, `HostHeader`, `EdgePolicy`, `BridgeState`, `PairingStatus` (host-hardening.md); `RootId`, `ContainedPath`, `TextPath`,
`PathIntent`, `CanonicalRoot`, `PathRule` (filesystem-scope.md); `SecurityAuditRecord`, `AuditPayload`, `SecurityEvent`,
`ClockKind`, `PairRefusal` (audit-and-secrets.md); `UntrustedText` (threat-model.md). `PermissionState` is a field of
`SessionState` (requested in [_interfaces.md](_interfaces.md)). The Rust blocks of this area state the shape of the code that Noema
emits (ADR-0015); the placement of each type follows rulings-r1 R1.1 (capabilities.md §2).

## 7. Public interfaces

| Interface | Kind | Defined in |
|---|---|---|
| `authorize(&AppState, &CommandEnvelope)` | pure function, called by transition as its first step after payload decoding; module `authz` of `eidovra-core` (ADR-0130) | grants.md §4 |
| `authorize_query(&AppState, &QueryEnvelope)` | pure function, called by `query` before it reads (ADR-1018) | grants.md §5 |
| `required_permissions(&Command, ...)` | pure function | capabilities.md §4 |
| `covers(&GrantScope, &CommandTarget)`, `scope_covers(&GrantScope, &GrantScope)` | pure functions | capabilities.md §5 |
| `contain_text(&CanonicalRoot, &str)` | pure string rules, in the core | filesystem-scope.md §2 |
| `contain_fs(&CanonicalRoot, &TextPath, PathIntent)` | boundary metadata rules and the exclusive create or atomic rename | filesystem-scope.md §2 |
| `cmd:permission.grant`, `cmd:permission.revoke`, `cmd:permission.revoke_all`, `cmd:permission.apply_profile`, `cmd:permission.set_policy` | commands | permission-commands.md §2 |
| `qry:permission.actor`, `qry:permission.check`, `qry:permission.policy` | queries | permission-commands.md §3 |
| Error codes of the `permission` namespace | error codes (`err:permission.*`) | permission-commands.md §5 |
| `eidovra-sdk` (in-process client, actor `sdk`, no connection; a remote client is an agent session) and `eidovra-bench` | the SDK holds Human trust with no `host.*` capability; the benchmark crate is not a connection and holds no capability | capabilities.md §3.1, grants.md §7 (AC-SEC-004.4) |

## 8. Functional transformations

| Transformation | Input to output | Where |
|---|---|---|
| Authorize a command | (state, envelope) → unit or `permission.denied` | grants.md §4 |
| Authorize a query | (state, query envelope) → unit or `permission.denied` | grants.md §5 |
| Derive required permissions | command, session, project → list of `Permission` | capabilities.md §4 |
| Resolve a connection to an actor | connection kind, token state → `ActorId` and trust | capabilities.md §3.1, host-hardening.md §2 |
| Apply a profile | (state, actor, profile, scope) → grants added at scope | grants.md §2 G6 |
| Contain a path | (root, text) → text result (core), then (root, text, intent) → canonical path (boundary) | filesystem-scope.md §2.1 |
| Verify an audit chain | file set → first failing seq or success | audit-and-secrets.md §2.2 |
| Check a bridge frame | (state, frame) → accept or replay refusal | host-hardening.md §4.3 |

## 9. Algorithms

| Algorithm | Location |
|---|---|
| Permission check with covering scope | grants.md §4 |
| Target resolution from identifier fields | capabilities.md §4.3 |
| Containment with reparse and link checks and exclusive create | filesystem-scope.md §2.1 |
| Token lookup by BLAKE3 hash in an ordered table | host-hardening.md §2.2 T2 |
| Monotonic expiry | host-hardening.md §2.3 |
| Fuel charging | resource-limits.md §3.1 |
| Audit hash chain (BLAKE3 derive-key over canonical bytes) and set verification | audit-and-secrets.md §2.2 |

## 10. State transitions

| Machine | States and transitions | Where |
|---|---|---|
| Grants of an actor | absent → present (grant, profile) → absent (revoke, revoke_all, agent.close, bridge close); a no-op grant leaves the state | grants.md §2 |
| Pairing | Unpaired → Paired (one-shot token, matching origin) → Unpaired (close); failed pair → Closed | host-hardening.md §4.1 |
| Pairing token | Issued → Consumed (first successful pair) or Expired (monotonic deadline) | host-hardening.md §2.2 |
| Agent token | Issued → Expired (idle, `agent.close`, host stop) | host-hardening.md §2.2 T6 |
| Bridge sequence | `last_seq` advances by exactly one per accepted frame | host-hardening.md §4.3 |
| Audit file | current → rotated (at 16 MiB) → deleted (oldest, when a new rotation needs the slot) | audit-and-secrets.md §2.3 |

## 11. Mathematical semantics

- `covers` is a partial order on targets: `Host` ⊇ `Project(p)` ⊇ `Document(p, d)` ⊇ `Branch(p, d, b)`. A grant at scope `S` covers a target `t`
  exactly when `t` lies in the set of targets `S` names; `scope_covers(outer, inner)` is the same order between scopes.
- `has_right(actor, p)` is true when the actor's trust is `Host`; or it is `Human` and `p` is not `host.clock`, `host.effects` or
  `host.audit`, and for the actors `cli` and `sdk` is not `host.user` either (ADR-1017); or it is `Agent` and some grant of the actor has `p`'s capability and covers `p`'s target, or `p` is scope-free.
- No agent installs a grant or opens a session (rules G2 and G8), and no agent holds a Host-scope grant (rule G9), so the
  grant relation is closed under delegation: no sequence of agent-only commands yields a right that the human did not hold.
- Fuel: a decode charges `F = Σ bytes_read + Σ bytes_written + 64·symbols + 16·elements + 1,024·nodes` for job and generator decoders, and
  `Σ bytes_read + 16·elements` for non-job parsers (resource-limits.md §3.1); the operation that would make the running total exceed the budget
  is not started.
- `contain_text` is the identity on canonical roots and maps every accepted relative path to a text result whose components contain no separator,
  no `.` or `..`, and no reserved name; `contain_fs` maps that text to a path whose canonical ancestor set includes the root.

## 12. Invariants

### INV-SEC-001 — A denied envelope leaves the state unchanged
- **Statement:** When `authorize` refuses an envelope, `transition` returns `Err` and the input state is kept unchanged; no handler runs and no effect is produced.
- **Verification:** property (TEST-SEC-002)

```formal
statement := all(P, state_envelope_pair,
        holds(is_err(authorize(state(P), envelope(P))))
        => holds(is_err(transition(state(P), envelope(P)))
                 and apply.state_after(state(P), envelope(P)) == state(P)
                 and apply.handler_calls(state(P), envelope(P)) == 0
                 and apply.effects_run(state(P), envelope(P)) == [])).
evidence := universal.
```

### INV-SEC-002 — Authorization precedes dispatch
- **Statement:** Within one envelope, every permission check happens before any commit: `authorize` (architecture/transition.md §2 step 1) runs before dispatch (step 5), and `authorize_effects` (step 5c, grants.md §4.1) runs after the handler has returned its effects and before the state is committed (step 6 onward), so a partially applied transaction cannot precede a refusal.
- **Verification:** property (TEST-SEC-002)

```formal
statement := all(P, state_envelope_pair,
        all(I, u64,
            holds(I < array.len(arch.transition_trace(state(P), envelope(P))))
            => ((holds(array.get(arch.transition_trace(state(P), envelope(P)), I) == "dispatch"
                       or array.get(arch.transition_trace(state(P), envelope(P)), I) == "commit")
                 => holds(array.any(array.take(arch.transition_trace(state(P), envelope(P)), I), Step => Step == "authorize")))
                & (holds(array.get(arch.transition_trace(state(P), envelope(P)), I) == "commit")
                   => holds(array.any(array.take(arch.transition_trace(state(P), envelope(P)), I), Step => Step == "authorize_effects")))))).
evidence := universal.
```

### INV-SEC-003 — Agents never hold host capabilities
- **Statement:** No actor of trust `Agent` has a `host.clock`, `host.effects` or `host.audit` entry in its grants, and no path of grants.md §2 adds one.
- **Verification:** property (TEST-SEC-006)

```formal
statement := all(R, session_run,
        all(C, capability,
            holds(array.any(agent_grant_capabilities(final_state(R)), Same(C)))
            => holds(C \== HostClock() and C \== HostEffects() and C \== HostAudit()))).
evidence := universal.
```

### INV-SEC-004 — Token text and token hashes never leave the boundary
- **Statement:** No persisted object, export, report, diagnostic record, domain event or audit record contains token text or a stored token hash.
- **Verification:** integration (TEST-SEC-033)

```test
kind := integration.
given := [generated(500, "scripted_session"), fixture("produced_outputs", ["persisted_object", "export", "report", "diagnostic_record", "domain_event", "audit_record"])].
do := [scripted_sessions_run, produced_files_scanned].
expect := [token_text_matches == 0, stored_token_hash_matches == 0].
```

### INV-SEC-005 — Every admitted path is canonical and under its root
- **Statement:** Every path that a boundary creates, reads or replaces for a client or an input lies under its canonical root after resolution, and no reparse point or linked file is in its existing path.
- **Verification:** fuzz (TEST-SEC-018)

```formal
statement := all(C, contain_fs_case,
        holds((\+ is_err(contain_fs(root(C), text_path(C), intent(C)))))
        => holds(path.is_under(fs.resolve(fs.intended_path(root(C), text_path(C))), path(root(C)))
                 and array.len(fs.reparse_or_linked_components(C)) == 0)).
evidence := universal.
```

### INV-SEC-006 — No decoder allocates past a checked bound
- **Statement:** No decoder or parser allocates a buffer whose size exceeds a ceiling of resource-limits.md that was not checked before the allocation.
- **Verification:** property (TEST-SEC-022)

```formal
statement := all(R, decoder_run,
        all(A, allocation,
            holds(array.any(allocations(R), Same(A)) and size(A) > ceiling_value(A))
            => holds(array.any(checks_before(R, A), Same(ceiling(A)))))).
evidence := universal.
```

### INV-SEC-007 — The audit chain detects change
- **Statement:** Verification of an audit chain reports the first affected `seq` whenever a record is changed, removed from the middle or reordered.
- **Verification:** property (TEST-SEC-034)

```formal
statement := all(C, audit_chain_case,
        all(M, mutation_kind,
            holds(verify(mutate(chain(C), M, record(C))) == Err(first_affected_seq(chain(C), M, record(C)))))).
evidence := universal.
```

### INV-SEC-008 — Core and parser crates contain no unsafe code
- **Statement:** The crates of the functional core (emitted from Noema definitions, ADR-0015), `eidovra-security` and the parser crates of untrusted-input.md §1 contain no `unsafe` code.
- **Verification:** static-analysis (TEST-SEC-037)

```formal
statement := all(M, workspace_member,
        holds(unsafe_forbidden_crate(M))
        => holds(array.len(rust.unsafe_tokens(M)) == 0)).
evidence := static("workspace scan of TEST-SEC-037").
```

## 13. Error behaviour

Every refusal is a typed value (contracts §16). Errors of this area use the `permission` namespace (permission-commands.md §5). Refusals
of owner formats and generators use the owner's code (resource-limits.md §5). A refusal never changes state, never echoes a secret, and
never names a path outside the root. A denied command returns `err:permission.denied` with no details and no path (ADR-1018); the first failing permission, in the order of `required_permissions`, is recorded in the audit log. An
unresolvable identifier returns `err:permission.denied` to an agent, so the response does not reveal whether the identifier exists.

## 14. Edge cases

| Case | Behaviour | Where |
|---|---|---|
| Actor with no entry, not a reserved name | Holds nothing; every command and query is denied | grants.md §4 |
| Reserved name (`host`, `user`, `cli`, `sdk`, `cli-unauthenticated`, `bootstrap`, `bridge`) as an agent id | `err:permission.invalid_name` (`reason = "reserved"`) | capabilities.md §3.1 |
| CLI run without a valid credential | Actor `cli-unauthenticated`; every command denied; `CliRun` recorded with `authenticated = false` | host-hardening.md §2.4, ADR-1010, ADR-1017 |
| Document not open, agent caller | `err:permission.denied` (no existence leak) | capabilities.md §4.3 |
| Document not open, host or human caller | the owner's `document.not_open` | capabilities.md §4.3 |
| Agent query with no document argument | `err:permission.invalid_scope` with `missing = "document"` | capabilities.md §4.6 |
| Transaction with a denied child | whole transaction refused; the error carries the child's index path | capabilities.md §4.5 |
| Grant that already exists | no-op, `changed = false`, revision unchanged | grants.md §2 G1 |
| Revoke of a missing grant | `permission.grant_not_found` | permission-commands.md §2 |
| Grant to `host` or `user` | `permission.actor_is_base` | permission-commands.md §2 |
| Clock step backwards during pairing or idle | expiry is not changed (monotonic clock) | host-hardening.md §2.3 |
| Reserved device name in an export path | refused on every platform | filesystem-scope.md §2.1 step 5 |
| Second hard link to a file inside the root | read refused with `F-SEC-09` | filesystem-scope.md §2.1 step 9 |
| Non-NFC path name | refused with `F-SEC-02`, never normalized | filesystem-scope.md §2.1 step 1, AC-SEC-015.6 |
| Oversize HTTP request body | status 413, no body, connection closed | resource-limits.md §5 |
| Second bridge while one is paired | refused with `used` | host-hardening.md §4.1 |
| Session ceiling reached | `err:permission.limit_exceeded` with the ceiling's name; no state change | resource-limits.md §2.5 |
| Panic in a parser or handler | `err:app.internal` on native; the state is the last committed one | untrusted-input.md E5, ADR-1016 |

## 15. Resource constraints

The numbers are in [resource-limits.md](resource-limits.md) §2 to §4. Grants are bounded at 1,024 per actor and 256 actors; profiles at 16
(capabilities.md §2); the pairing token lives 60 s to 900 s and the agent token 30 minutes idle (host-hardening.md §2.2); the audit file rotates at
16 MiB with 8 files kept (audit-and-secrets.md §2.3); the bridge and listener limits and the edge deadlines are in host-hardening.md §6; the session
ceilings are in resource-limits.md §2.5.

## 16. Platform considerations

- Implementation (ADR-0015): the functional core of this area (the authorization rules, containment text rules and parsers) is
  emitted from Noema definitions; the host edge, token table, bridge, filesystem adapters and CSP delivery are the trusted runtime.
  The rules of this area bind both.
- Windows: reparse points, `CREATE_NEW`, case-insensitive comparison, the link count and the reserved names apply in filesystem-scope.md §2.3; the
  discovery file, the CLI credential and the audit directory ACL grant only the current user.
- POSIX: `0600` for private files; `O_NOFOLLOW` and `openat` where available.
- Browser: no file system except OPFS and user-selected files; the CSP and the import list of supply-chain-and-wasm.md §3 and §4; no
  `SharedArrayBuffer`.
- Local Network Access: the pairing design does not rely on the browser's permission prompt; the origin allowlist and the token are the gate
  (MCP hosting §5).
- Clocks: expiry uses the monotonic clock of the native host (host-hardening.md §2.3); wall-clock time is metadata only.

## 17. Security considerations

This whole document is the security design. The threat model is in [threat-model.md](threat-model.md); the residual risks it accepts are
listed in its §5 and recorded in ADR-1005, ADR-1010 and ADR-1015. A change to any rule here needs a superseding ADR and the matching TEST-SEC update.

## 18. Interaction behaviour

- Permission state is visible to the user through `qry:permission.actor` in the MCP panel of UI (read-only). Changes come from the human
  actor through commands, the preference file, or the CLI with its credential.
- A denied action reports `err:permission.denied` with no details. The capability and the target are recorded in the audit log, where the human sees them, so the answer to an agent discloses neither another actor's rights nor whether a target exists (ADR-1018).
- There is no interactive consent prompt in version 1. The configured profile is the consent.

## 19. Testing requirements

[tests.md](tests.md) lists every TEST-SEC identifier with its verification. Every acceptance criterion of this area has at least one test;
every invariant of §12 has at least one test. Tests and campaigns run on the stacked tip under the coordinator's gate, not per change.
Under ADR-0015 the pure rules of this area (`authorize`, `authorize_query`, `required_permissions`, `covers`, `scope_covers`,
`Capability::parse`, `contain_text` and every parser) are tested by agreement between the Rust that Noema emits and Noema's
reference machine on the fixtures of tests.md; the property, exhaustive and fuzz tests run on the emitted code as a regression.
The boundary rules (listener, tokens, bridge, `contain_fs`, CSP) are tested on the trusted runtime.

## 20. Acceptance criteria

The acceptance criteria are those of the requirements below and in each file. The requirements of this area are:

| Requirement | Title | File |
|---|---|---|
| REQ-SEC-001 | Least privilege by default | capability-requirements.md |
| REQ-SEC-002 | Every command is authorized in transition | capability-requirements.md |
| REQ-SEC-003 | Scopes bound agent writes to their branch | capability-requirements.md |
| REQ-SEC-004 | Host capabilities are reachable only by the host | capability-requirements.md |
| REQ-SEC-005 | No privilege escalation through permission commands | capability-requirements.md |
| REQ-SEC-006 | Queries are authorized as data by query | capability-requirements.md |
| REQ-SEC-007 | Human-only effects are refused for agents | capability-requirements.md |
| REQ-SEC-008 | Permission commands are session-only, atomic and committed after their record | permission-commands.md |
| REQ-SEC-009 | Permission commands carry the error codes they can return | permission-commands.md |
| REQ-SEC-010 | Loopback-only listener | host-hardening.md |
| REQ-SEC-011 | Host and Origin allowlists | host-hardening.md |
| REQ-SEC-012 | Content type and method restriction | host-hardening.md |
| REQ-SEC-013 | Tokens are 256-bit, hashed, carried in one place and expired by the monotonic clock | host-hardening.md |
| REQ-SEC-014 | Bridge frames are sequenced and replays are refused | host-hardening.md |
| REQ-SEC-015 | Every file path is contained | filesystem-scope.md |
| REQ-SEC-016 | Links are never followed for creation, and linked files are not read | filesystem-scope.md |
| REQ-SEC-017 | Roots do not nest | filesystem-scope.md |
| REQ-SEC-018 | Bounds before allocation | resource-limits.md |
| REQ-SEC-019 | Decoded output is bounded by declared sizes and a job budget | resource-limits.md |
| REQ-SEC-020 | Fuel is deterministic and parsers are step-bounded | resource-limits.md |
| REQ-SEC-021 | Withdrawn (ADR-1020): no archive input in version 1 | resource-limits.md |
| REQ-SEC-022 | Input sizes are bounded at the boundary | resource-limits.md |
| REQ-SEC-023 | Parsers meet the parser rules and the fuzz campaigns; panics are internal errors | untrusted-input.md |
| REQ-SEC-024 | Malicious input executes nothing and writes nothing | untrusted-input.md |
| REQ-SEC-025 | Errors and logs carry no secrets and no outside paths | untrusted-input.md |
| REQ-SEC-026 | No secrets in project data | audit-and-secrets.md |
| REQ-SEC-027 | The audit chain verifies and detects change | audit-and-secrets.md |
| REQ-SEC-028 | Security events are recorded and durable before the response | audit-and-secrets.md |
| REQ-SEC-029 | Dependencies pass the supply-chain policy | supply-chain-and-wasm.md |
| REQ-SEC-030 | Unsafe code is confined to the allow-list | supply-chain-and-wasm.md |
| REQ-SEC-031 | The browser page is sandboxed | supply-chain-and-wasm.md |
| REQ-SEC-032 | Every threat has a mitigation requirement or a recorded acceptance | threat-model.md |
| REQ-SEC-033 | Per-actor and per-session ceilings refuse the next command | resource-limits.md |
| REQ-SEC-034 | Edge deadlines free connection slots | host-hardening.md |
| REQ-SEC-035 | Free text reaching an agent is marked as data | threat-model.md |
| REQ-SEC-036 | A CLI run holds Human authority only with its credential | host-hardening.md |
| REQ-SEC-037 | Each connection maps to exactly one actor with a defined trust | host-hardening.md |
| REQ-SEC-038 | Merges and destructive confirmations need their own rights | permission-commands.md |
| REQ-SEC-039 | A human revokes one grant from the UI | permission-commands.md |
| REQ-SEC-040 | The `trusted` profile is opt-in, human-granted and audited | permission-commands.md |

## Terms

- **Capability** (`term:capability`): A named right of an actor, either a namespace right (`read.<ns>`, `write.<ns>`) or a special right (capabilities.md §2).
- **Grant scope** (`term:grant-scope`): The part of the project, document or branch that a grant covers; the containment order is Host, Project, Document, Branch.
- **Trust class** (`term:trust-class`): The base rights of an actor before explicit grants: Host (all), Human (all except host.clock, host.effects and host.audit), Agent (none).
- **Connection actor** (`term:connection-actor`): The one `ActorId` that the boundary assigns to each connection kind (capabilities.md §3.1).
- **Scope-free rule** (`term:scope-free-rule`): A command with no document target (capabilities.md §4.4) is covered by any grant of its capability, at any scope.
- **Fuel** (`term:fuel`): The deterministic work count that bounds a pure decode or job, charged by the rules of resource-limits.md §3.

## References

Verified on 2026-12-07 unless marked as cited from another area's document.

- Model Context Protocol, specification 2025-11-25, transports, Streamable HTTP security warning (Origin validation, 403 refusal, localhost binding, authentication): https://modelcontextprotocol.io/specification/2025-11-25/basic/transports
- Chrome Developers, Local Network Access (coverage of fetch, subresource and subframe requests to loopback and private addresses; WebSocket not gated in Chrome 138; permission prompt): https://developer.chrome.com/blog/local-network-access
- cargo-deny, advisories configuration (`yanked`, `unmaintained`, `unsound`, `ignore`): https://embarkstudios.github.io/cargo-deny/checks/advisories/cfg.html
- cargo-vet, documentation (audits, exemptions, imported audits): https://mozilla.github.io/cargo-vet/
- Cited from ASE `formats/ase-chunks.md` and `formats/png-gif.md` (not re-verified here): RFC 1950 zlib, https://www.rfc-editor.org/rfc/rfc1950; RFC 1951 DEFLATE, https://www.rfc-editor.org/rfc/rfc1951
- BLAKE3 derive-key mode, as used by contracts §12 and this area's token and audit hashes: the context string is the first input of the derivation (contracts §12 and ADR-0012 cite the construction; no external claim beyond it is made here).
- Rust standard library, `std::time::Instant` (checked 2026-12-07: a monotonically nondecreasing measurement that may jump forward and is not guaranteed steady; used for token expiry in host-hardening.md §2.3, where a forward jump can only expire a token earlier): https://doc.rust-lang.org/std/time/struct.Instant.html
- Microsoft Learn, `BY_HANDLE_FILE_INFORMATION` (checked 2026-12-07: `nNumberOfLinks` is the number of links to the file, always 1 on FAT and possibly more on NTFS): cited above for rule F-SEC-09.
