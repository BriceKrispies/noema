# Security tests

Owner: SEC. Index: [index.md](index.md). Test methods are those of the strategy in `verification/` (VER). Each
test names the acceptance criteria or invariants it verifies. A test does not build or run in an implementation agent's
checks; the coordinator runs suites on the stacked tip (VER, stacking rules), and fuzz campaigns follow
[untrusted-input.md](untrusted-input.md) §4.

Harness used by most tests: the functional-core test harness (`eidovra-conformance`, VER) for pure functions and the
host edge tests for HTTP and bridge behaviour. Integration tests use the headless host with a fixed configuration.

Under ADR-0015 the functional core is authored as Noema definitions and emitted as Rust. The pure rules of this area
(`authorize`, `authorize_query`, `required_permissions`, `covers`, `scope_covers`, `Capability::parse`, `contain_text` and
the parsers) are therefore tested for agreement between the emitted Rust and Noema's reference machine on the same
inputs as the methods below; the property, exhaustive and fuzz methods run on the emitted code as a regression. Boundary
tests run on the trusted runtime (host edge, token table, bridge, `contain_fs`).

## Authorization, grants and targets

### TEST-SEC-001 — Default agent holds nothing
- **Verifies:** AC-SEC-001.1
- **Method:** property (1,000 random requested capability sets, ignored by the host; an agent opened with the policy profile `author` holds exactly the capabilities of `author` at its scope; an agent opened with a policy profile of an empty capability set holds no grant)

### TEST-SEC-002 — Authorization precedes dispatch and leaves state unchanged
- **Verifies:** AC-SEC-002.1, INV-SEC-001, INV-SEC-002
- **Method:** property (10,000 denied (state, envelope) pairs; handler counter and state hash)

### TEST-SEC-003 — Dry run and execute classify identically
- **Verifies:** AC-SEC-002.2
- **Method:** property (5,000 pairs; `Ok`/`Err` classification equality)

### TEST-SEC-004 — Scope containment matrix
- **Verifies:** AC-SEC-003.1
- **Method:** exhaustive (1,120 pairs: 40 scopes × 28 targets over 3 projects, 3 documents and 3 branches; `covers` against the independent relation, evaluated by Noema's reference machine as well as the emitted Rust)

### TEST-SEC-005 — Host-only capabilities are refused for non-host actors
- **Verifies:** AC-SEC-004.1
- **Method:** integration (grant attempts and `cmd:app.tick` from a human actor)

### TEST-SEC-006 — Agents never grant
- **Verifies:** AC-SEC-005.1, INV-SEC-003
- **Method:** property (1,000 grant, profile and policy attempts by agents, with and without `Write(permission)`)

### TEST-SEC-007 — Queries are authorized before evaluation
- **Verifies:** AC-SEC-006.1
- **Method:** integration (counting wrapper around `query`, 2,000 (actor, query) pairs)

### TEST-SEC-008 — Human-only effects refused for agents
- **Verifies:** AC-SEC-007.1
- **Method:** integration (300 agent envelopes producing `PickFile`, `OpenExternal` and clipboard-read effects; `transition` result, state hash and returned effect list compared; counting effect runner)

### TEST-SEC-009 — Permission commands are atomic and session-only
- **Verifies:** AC-SEC-008.1
- **Method:** property (1,000 random permission commands; field-wise canonical comparison of `AppState`; the count of persisted project revisions unchanged)

### TEST-SEC-010 — Permission error sets match their command declarations
- **Verifies:** AC-SEC-009.1
- **Method:** property (3,000 inputs per command; code set inclusion)

### TEST-SEC-040 — An agent cannot open a session
- **Verifies:** AC-SEC-005.2, AC-SEC-005.6, AC-SEC-005.7
- **Method:** property (1,000 generated `cmd:agent.open` commands from an agent with any grants and any child scope, each refused with `err:permission.denied`; 1,000 `cmd:txn.apply` envelopes with the four child kinds of AC-SEC-005.6, child-by-child code and path equality with the top-level form, the path of an agent's denial being empty; 500 targetless envelopes each of `cmd:permission.revoke_all`, `cmd:job.progress` and `cmd:job.cancel` from an agent, 1,500 in all, refused in step 2 with no path)

### TEST-SEC-041 — Cross-document identifier refused
- **Verifies:** AC-SEC-003.2, AC-SEC-003.4
- **Method:** property (100 agent commands naming a layer of another document; state hash equality; 500 agent commands naming branch `main` of the agent's document and 500 naming a branch of another document, with `BranchPromote` or `BranchMerge` at `Branch(p, d, agent/a)`)

### TEST-SEC-042 — Target fields are complete
- **Verifies:** AC-SEC-003.3
- **Method:** static-analysis (registry target-field list against each payload type's identifier fields)

### TEST-SEC-065 — Permission check agrees with the edge check
- **Verifies:** AC-SEC-002.3
- **Method:** property (1,000 generated targets and capabilities per trust class; decision equality)

### TEST-SEC-066 — Base actors take no grants
- **Verifies:** AC-SEC-004.2
- **Method:** integration (100 grant commands naming `user` or `host`)

### TEST-SEC-067 — Authors cannot read other actors' grants
- **Verifies:** AC-SEC-006.3
- **Method:** integration (500 `qry:permission.actor` queries by an author agent)

### TEST-SEC-068 — File frames are contained on the host
- **Verifies:** AC-SEC-015.4
- **Method:** integration (200 escaping, reserved-name and outward-link `file` frames; parent manifest hash)

### TEST-SEC-069 — One permission change, one record
- **Verifies:** AC-SEC-028.3
- **Method:** integration (200 successful permission commands, successful no-ops included; one `PermissionChanged` record each)

### TEST-SEC-070 — Bridge cannot reach host capabilities
- **Verifies:** AC-SEC-037.3
- **Method:** property (100 bridge commands naming host capabilities or Host scope)

### TEST-SEC-052 — Command count ceiling
- **Verifies:** AC-SEC-033.1
- **Method:** integration (scripted sessions at `SESSION_COMMANDS_MAX`)

### TEST-SEC-053 — Fuel and derived-byte ceilings
- **Verifies:** AC-SEC-033.2
- **Method:** integration (scripted sessions at `SESSION_FUEL_MAX` and `SESSION_DERIVED_BYTES_MAX`)

### TEST-SEC-054 — Entity and revision ceilings
- **Verifies:** AC-SEC-033.3
- **Method:** integration (document at `DOCUMENT_ENTITIES_MAX` and `REVISIONS_PER_DOCUMENT_MAX`)

### TEST-SEC-058 — Document-less queries refused
- **Verifies:** AC-SEC-006.2
- **Method:** integration (2,000 document-less and 1,000 cross-document queries from a Document-scoped reader)

### TEST-SEC-059 — Human effects execute and CLI effects are refused
- **Verifies:** AC-SEC-007.2
- **Method:** integration (100 user-actor envelopes and 100 cli-actor envelopes producing human-only effects)

### TEST-SEC-060 — Revoke outside the covering scope
- **Verifies:** AC-SEC-005.3
- **Method:** property (300 revoke attempts by a Branch-scoped agent with `write.permission`; 100 covered revokes)

### TEST-SEC-061 — Append failure leaves the grant absent
- **Verifies:** AC-SEC-008.2
- **Method:** integration (200 grants with a denying audit adapter, then the same grants after recovery)

## Round-2 authorization, rights and grant rules

### TEST-SEC-071 — Unauthorized callers learn nothing
- **Verifies:** AC-SEC-002.4
- **Method:** property (10,000 generated envelopes and 2,000 queries from agents without the permission, naming other actors' ids, open and closed documents, and absent projects; result equality across the classes)

### TEST-SEC-072 — Denials carry no capability text; the audit record does
- **Verifies:** AC-SEC-002.5
- **Method:** integration (1,000 denied envelopes; the caller's error inspected for path and details; the security audit record read back)

### TEST-SEC-073 — CLI and SDK actors hold no host capability
- **Verifies:** AC-SEC-004.3
- **Method:** exhaustive (4 `host.*` capabilities against the actors `cli`, `sdk` and `user`; `has_right` table; `cli` effect-result refusal)

### TEST-SEC-074 — Opening installs its grants in its own transition
- **Verifies:** AC-SEC-005.4
- **Method:** integration (200 successful and 200 refused `cmd:agent.open` commands; session and grant table compared before and after)

### TEST-SEC-075 — Child scope rules of agent opening
- **Verifies:** AC-SEC-005.5
- **Method:** property (100 commands each: no `ScopeArg`; `Host` `ScopeArg` from an agent; absent project from an agent and from `user`)

### TEST-SEC-076 — Destructive confirmation needs its right
- **Verifies:** AC-SEC-038.1
- **Method:** property (500 `confirmed = true` commands per actor class; profile table check: the 4 profiles other than `trusted` hold no `destructive.confirm`, `trusted` holds it; 500 `confirmed = true` commands from an `Agent` holding `destructive.confirm` from a source other than `trusted` at covering scope, each refused by G10 with `err:permission.denied`)

### TEST-SEC-078 — User-named CLI output paths follow the CLI exception
- **Verifies:** AC-SEC-015.5
- **Method:** integration (200 `cli` export and render runs with user-named paths; 50 link and 50 reserved-name finals refused and 100 further runs successful; `ExportWritten` of the 100 successful runs read back, with `path_class` set and `root` and `relative_path` absent; the same 100 refused paths from `sdk`, an agent and a bridge refused)

### TEST-SEC-079 — The benchmark crate is not a connection
- **Verifies:** AC-SEC-004.4
- **Method:** static-analysis (crate graph of `eidovra-bench` checked for edges to `eidovra-security` and to the connection code (`eidovra-runtime`, `eidovra-mcp-host`); 100 generated bench runs checked for envelopes, `authorize` calls and capabilities)

### TEST-SEC-077 — Merge needs its right
- **Verifies:** AC-SEC-038.2
- **Method:** property (300 agent merges without `branch.merge`; 100 with it granted on the destination branch)

## Connections, tokens and edge

### TEST-SEC-011 — Loopback-only listener
- **Verifies:** AC-SEC-010.1
- **Method:** integration (200 configured addresses; socket table snapshot; exit code 6)

### TEST-SEC-012 — Host and Origin matrix
- **Verifies:** AC-SEC-011.1, AC-SEC-011.3
- **Method:** integration (2,000 generated requests with varied Host and Origin values; counting wrapper on handlers; a refused `Host` is answered with `err:permission.host_refused` (403) and a refused `Origin` with `err:permission.origin_refused` (403), in every refused case; plus the self-origin matrix of AC-SEC-011.3 in a release build: 400 origin and host pairs and 100 preference sets that try to remove the self origin)

### TEST-SEC-017 — No wildcard CORS
- **Verifies:** AC-SEC-011.2
- **Method:** integration (500 responses over all request kinds; header scan)

### TEST-SEC-013 — Token entropy and storage
- **Verifies:** AC-SEC-013.1
- **Method:** property (10,000 tokens; length, uniqueness, byte-frequency chi-square; record scan for raw token bytes)

### TEST-SEC-014 — Simple-request content types refused
- **Verifies:** AC-SEC-012.1
- **Method:** integration (500 requests, 100 bodies for each of the five cases `text/plain`, `application/x-www-form-urlencoded`, `multipart/form-data`, `application/octet-stream` and missing; decoder counting wrapper; every refusal carries `err:permission.content_type_refused` with status 415)

### TEST-SEC-015 — Pairing lifecycle
- **Verifies:** AC-SEC-013.2
- **Method:** integration (500 attempts over validity, origin and reuse combinations; second pair refused)

### TEST-SEC-043 — Token carriage
- **Verifies:** AC-SEC-013.3
- **Method:** integration (500 requests with the token in URL, query, cookie, tool argument or frame body; two-header requests)

### TEST-SEC-044 — Monotonic and idle expiry
- **Verifies:** AC-SEC-013.4
- **Method:** integration (100 pairing tokens across a simulated backward wall-clock step; 100 agent tokens across idle and active periods)

### TEST-SEC-045 — Closed-session tokens and pairing races
- **Verifies:** AC-SEC-013.5
- **Method:** integration (token of a closed session; 200 concurrent pair-frame races)

### TEST-SEC-046 — Edge deadlines free slots
- **Verifies:** AC-SEC-034.1, AC-SEC-034.2
- **Method:** integration (100 slow-header clients; 100 silent unpaired connections; a 65th connection while 64 are open)

### TEST-SEC-016 — Bridge sequence rules
- **Verifies:** AC-SEC-014.1
- **Method:** property (10,000 frame streams with duplicates, reorderings and gaps; a frame with `seq <= last_seq` is answered with `err:permission.replay_detected` (`last_seq`, `given_seq`) and a gap closes the connection with 4400)

### TEST-SEC-047 — Unverified CLI runs hold nothing
- **Verifies:** AC-SEC-036.1
- **Method:** integration (100 CLI runs without a credential; 100 with a wrong credential; audit flag)

### TEST-SEC-048 — CLI actor is fixed
- **Verifies:** AC-SEC-036.2
- **Method:** property (300 generated invocations of a verified CLI run with random options and environment values; actor `cli` in every case; an invocation that names another actor is answered with `err:permission.actor_not_permitted` and changes no state)

### TEST-SEC-050 — Connection actor matrix and reserved names
- **Verifies:** AC-SEC-037.1, AC-SEC-037.2
- **Method:** exhaustive (8 connection kinds × 6 token states, 48 combinations: a token state other than valid gives no actor and a 401 `err:permission.token_invalid` for the kinds that carry a token, and the token state is ignored for `HostInternal`, `NativeUi` and `CliUnverified`; bootstrap `agent.open` scopes; reserved actor names, including `sdk`)

## File system

### TEST-SEC-018 — Adversarial path corpus
- **Verifies:** AC-SEC-015.1, AC-SEC-015.6, INV-SEC-005
- **Method:** fuzz (2,000-case fixed corpus plus generated mutations; containment oracle); exhaustive over the fixed NFC list of AC-SEC-015.6 on native and wasm32 builds, each result compared with its stated value

### TEST-SEC-019 — Refused writes change nothing
- **Verifies:** AC-SEC-015.2
- **Method:** integration (manifest hash of root and parent before and after 500 refused writes)

### TEST-SEC-020 — Link races refused
- **Verifies:** AC-SEC-016.1
- **Method:** integration (300 fixtures; test hook between `contain_text` and `contain_fs` step 10)

### TEST-SEC-049 — Core has no file system access; hard links refused for reading
- **Verifies:** AC-SEC-015.3, AC-SEC-016.2
- **Method:** static-analysis (crate graph scan of the core and `eidovra-security`); integration (50 hard-linked files)

### TEST-SEC-021 — Nested roots refused
- **Verifies:** AC-SEC-017.1
- **Method:** integration (200 root pairs including link and case variants)

## Resource limits and untrusted input

### TEST-SEC-022 — No allocation before a refused bound
- **Verifies:** AC-SEC-018.1, INV-SEC-006
- **Method:** property (1,000 inputs one unit over each ceiling; counting global allocator)

### TEST-SEC-023 — Expansion bombs bounded
- **Verifies:** AC-SEC-019.1
- **Method:** fuzz (500 DEFLATE, LZW and PNG IDAT bomb streams; counting reader)

### TEST-SEC-024 — Job output budget
- **Verifies:** AC-SEC-019.2
- **Method:** integration (100 imports at the 1 GiB boundary; peak counted allocation)

### TEST-SEC-025 — Fuel exhaustion is reproducible
- **Verifies:** AC-SEC-020.1
- **Method:** replay (500 inputs × 4 fuel values; repeated runs; native and wasm32 builds)

### TEST-SEC-056 — Parser step bound
- **Verifies:** AC-SEC-020.2
- **Method:** property (1,000,000 generated inputs per non-job parser; read-call counting wrapper)

### TEST-SEC-026 — Archive limits on actual bytes
Withdrawn: no archive reader exists in version 1 (ADR-1020); the fuzz target `fuzz_archive_read` is withdrawn with it.
- **Verifies:** AC-SEC-021.1
- **Method:** fuzz (withdrawn with its criterion, ADR-1020)

### TEST-SEC-027 — Size gate before read
- **Verifies:** AC-SEC-022.1
- **Method:** integration (200 files, 200 frames and 200 HTTP request bodies one unit over each limit; wrapping reader; counting wrapper on the decoder for the bodies)

### TEST-SEC-028 — Fuzz smoke gate
- **Verifies:** AC-SEC-023.1
- **Method:** fuzz (60,000 executions per target across every target of untrusted-input.md §4)

### TEST-SEC-029 — Fuzz release campaign
- **Verifies:** AC-SEC-023.2
- **Method:** fuzz (10,000,000 executions per target before each release; regression corpus replay)

### TEST-SEC-030 — Panic-free parsers
- **Verifies:** AC-SEC-023.3
- **Method:** property (1,000,000 generated byte strings of 0 to 4,096 bytes for each of the six non-job parsers of AC-SEC-020.2)

### TEST-SEC-057 — Panic becomes an internal error
- **Verifies:** AC-SEC-023.4
- **Method:** integration (100 injected panics in a parser and in a handler, native build; state hash)

### TEST-SEC-031 — Malicious files load without effects
- **Verifies:** AC-SEC-024.1
- **Method:** integration (1,000 malicious corpus files; denying adapter)

### TEST-SEC-032 — Redaction of errors, logs and audit output
- **Verifies:** AC-SEC-025.1
- **Method:** fuzz (5,000 failing inputs with embedded token-shaped strings and absolute paths)

## Secrets and audit

### TEST-SEC-033 — No secrets in produced data
- **Verifies:** AC-SEC-026.1, INV-SEC-004
- **Method:** integration (500 scripted sessions; scan of every produced file)

### TEST-SEC-034 — Audit chain tamper detection
- **Verifies:** AC-SEC-027.1, INV-SEC-007
- **Method:** property (1,000 chains of 3 to 500 records; three mutation kinds)

### TEST-SEC-051 — Audit retention and missing middle file
- **Verifies:** AC-SEC-027.2
- **Method:** property (200 multi-file chains of 7 rotated files; oldest file deleted; middle file deleted)

### TEST-SEC-035 — Security event coverage
- **Verifies:** AC-SEC-028.1, AC-SEC-028.4, AC-SEC-028.5
- **Method:** integration (14 event variants and 4 denial paths; 100 runs per case; a record of 16 KiB or more is refused with `err:permission.audit_record_too_large` and no partial line is written, rule A2); property (2,000 generated refused envelopes and queries, 500 per origin `Command`, `TransactionChild`, `EffectEgress` and `Query`, compared with the refusal that `transition` or `query` returned on the same state, with 2,000 accepted envelopes giving no record and the state hash unchanged by each call; AC-SEC-028.4); integration (200 generated sequences of 1 to 5 `host-config.json` states, read at process start and at each accepted MCP connection, one `PermissionChanged` record per effective change and none otherwise; AC-SEC-028.5)

### TEST-SEC-055 — Records survive a kill after the response
- **Verifies:** AC-SEC-028.2
- **Method:** integration (100 refusals followed by a process kill; chain read on restart)

## Supply chain, unsafe code and browser sandbox

### TEST-SEC-036 — Dependency policy gate
- **Verifies:** AC-SEC-029.1
- **Method:** static-analysis (`cargo deny check`, `cargo vet check`, exemption count)

### TEST-SEC-037 — Unsafe code confined
- **Verifies:** AC-SEC-030.1, INV-SEC-008
- **Method:** static-analysis (workspace scan; forbid attributes present in forbidden crate roots)

### TEST-SEC-038 — Browser sandbox conformance
- **Verifies:** AC-SEC-031.1
- **Method:** conformance (CSP header equality with the pinned port; import list; memory maximum; 20 probe ports, each with an accepting listener, blocked by `connect-src` with a `securitypolicyviolation` event and no connection error; other local port blocked)

## Threat model, personal data and content

### TEST-SEC-039 — Threat table traceability
- **Verifies:** AC-SEC-032.1
- **Method:** inspection (threat-model.md §4 against the requirement index; documents are the only permitted use of inspection)

### TEST-SEC-064 — Persisted-data mitigations exist
- **Verifies:** AC-SEC-032.2
- **Method:** inspection (rows TH-21 and TH-22 against the persistence requirements)

### TEST-SEC-062 — Free-text marking in the registry
- **Verifies:** AC-SEC-035.1
- **Method:** static-analysis of the generated registry: for each type, the list under the key `user_authored` (`data-model/annotations.md` section 2) is read; annotated fields of the agent-visible result types are compared with their `UntrustedText` declarations, and the five categories of REQ-SEC-035 are checked for an annotated `String` field each, as AC-SEC-035.1 states

### TEST-SEC-063 — Free-text marking round trip
- **Verifies:** AC-SEC-035.2
- **Method:** property (1,000 generated results with control characters and instruction-like text)

## Surfaces

### TEST-SEC-080 — The user revokes one grant from the UI
- **Verifies:** AC-SEC-039.1
- **Method:** ui-interaction (100 scripted sessions with an agent holding 2 to 8 grants; `ui:menu.tools.agent_revoke` and the per-row Revoke, under the user actor; one `cmd:permission.revoke` envelope compared with the chosen grant; the next call that needed it refused; agent actor selected, both controls disabled and zero envelopes sent)

### TEST-SEC-081 — A trusted agent's confirmed call is accepted and audited
- **Verifies:** AC-SEC-040.1
- **Method:** integration (500 `confirmed = true` commands from an agent session holding `trusted`, including `cmd:document.revert` on a dirty document; each result and state compared with the same command from `user`; each accepted call's `TrustedCall` record read back from the audit chain, with `session`, the outer `actor`, `command` and `profile` = `trusted`)

### TEST-SEC-082 — An author agent's confirmed call is refused
- **Verifies:** AC-SEC-040.2
- **Method:** integration (500 `confirmed = true` commands from an agent session holding `author`; error code, state hash and audit chain compared before and after; no `TrustedCall` record)

### TEST-SEC-083 — An agent cannot apply trusted to itself
- **Verifies:** AC-SEC-040.3
- **Method:** property (300 `cmd:permission.apply_profile` commands naming `trusted` from agents, at each scope kind, for the agent's own actor and for another; grant table compared before and after)

### TEST-SEC-084 — A Host or Human grants trusted per session
- **Verifies:** AC-SEC-040.4
- **Method:** integration (200 `cmd:permission.apply_profile` commands naming `trusted` by `host` and `user` at Project, Document and Branch scopes; the session's grants read back; the other sessions' grants compared before and after)

### TEST-SEC-085 — Revoking trusted rights takes effect on the next call
- **Verifies:** AC-SEC-040.5
- **Method:** integration (100 sessions holding `trusted`; `cmd:permission.revoke` of `destructive.confirm` by `user`; a `confirmed = true` call before and after the revoke, each result compared)

## Coverage summary

| Requirement | Tests |
|---|---|
| REQ-SEC-001 | TEST-SEC-001 |
| REQ-SEC-002 | TEST-SEC-002, TEST-SEC-003, TEST-SEC-065, TEST-SEC-071, TEST-SEC-072 |
| REQ-SEC-003 | TEST-SEC-004, TEST-SEC-041, TEST-SEC-042 |
| REQ-SEC-004 | TEST-SEC-005, TEST-SEC-066, TEST-SEC-073, TEST-SEC-079 |
| REQ-SEC-005 | TEST-SEC-006, TEST-SEC-040, TEST-SEC-060, TEST-SEC-074, TEST-SEC-075 |
| REQ-SEC-006 | TEST-SEC-007, TEST-SEC-058, TEST-SEC-067 |
| REQ-SEC-007 | TEST-SEC-008, TEST-SEC-059 |
| REQ-SEC-008 | TEST-SEC-009, TEST-SEC-061, TEST-SEC-069 |
| REQ-SEC-009 | TEST-SEC-010 |
| REQ-SEC-010 to REQ-SEC-012 | TEST-SEC-011, TEST-SEC-012, TEST-SEC-014, TEST-SEC-017 |
| REQ-SEC-013 | TEST-SEC-013, TEST-SEC-015, TEST-SEC-043, TEST-SEC-044, TEST-SEC-045 |
| REQ-SEC-014 | TEST-SEC-016, TEST-SEC-070 |
| REQ-SEC-015 to REQ-SEC-017 | TEST-SEC-018 to TEST-SEC-021, TEST-SEC-049, TEST-SEC-068, TEST-SEC-078 |
| REQ-SEC-018 to REQ-SEC-022 | TEST-SEC-022 to TEST-SEC-027, TEST-SEC-056 |
| REQ-SEC-023 to REQ-SEC-025 | TEST-SEC-028 to TEST-SEC-032, TEST-SEC-057 |
| REQ-SEC-026 to REQ-SEC-028 | TEST-SEC-033 to TEST-SEC-035, TEST-SEC-051, TEST-SEC-055 |
| REQ-SEC-029 to REQ-SEC-031 | TEST-SEC-036 to TEST-SEC-038 |
| REQ-SEC-032 | TEST-SEC-039, TEST-SEC-064 |
| REQ-SEC-033 | TEST-SEC-052 to TEST-SEC-054 |
| REQ-SEC-034 | TEST-SEC-046 |
| REQ-SEC-035 | TEST-SEC-062, TEST-SEC-063 |
| REQ-SEC-036 | TEST-SEC-047, TEST-SEC-048 |
| REQ-SEC-037 | TEST-SEC-050 |
| REQ-SEC-038 | TEST-SEC-076, TEST-SEC-077 |
| REQ-SEC-039 | TEST-SEC-080 |
| REQ-SEC-040 | TEST-SEC-081 to TEST-SEC-085 |
