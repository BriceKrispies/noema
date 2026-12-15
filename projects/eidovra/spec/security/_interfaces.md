# SEC interfaces

Owner: SEC. Index: [index.md](index.md). This file lists what SEC needs from other areas, what SEC provides, and the contract
issues found. SEC does not define other areas' types, commands, queries or error codes; it refers to them by the names their
owners give. Requests to other areas are written here; SEC does not edit other areas' documents.

## Consumes

| Owner | Identifier or name | What SEC needs |
|---|---|---|
| ARCH | `type:ActorId`, `type:CommandEnvelope`, `type:CommandId`, `type:QueryEnvelope` | Envelope fields used by `authorize` and `authorize_query` (`actor`, `command`, `mode`, `request`); `ActorId` text is the reserved-name space of capabilities.md §3.1 |
| ARCH | `type:Command` and its namespace variants, and the payload types with their identifier fields | Input of `required_permissions`; target fields are derived from the identifier-typed fields of each payload (capabilities.md §4.3) |
| ARCH | `type:CommandError`, `type:ErrorDetails` | Error values returned by `authorize` and the `permission` codes |
| ARCH | `type:QueryRequest`, `type:QueryError` | `QueryRequest` is the `request` field of the `QueryEnvelope` that `authorize_query(&AppState, &QueryEnvelope)` takes; `QueryError` is its error value. The actor is always taken from the envelope |
| ARCH | `type:AppState`, `type:SessionState` (with new field `permissions: PermissionState`, CI-SEC-03), `session.active_document`, `session.documents[..].branch` | State read by `authorize`, `authorize_query` and target resolution (capabilities.md §4.3) |
| ARCH | `type:LogRecord`, `type:DomainEvent` | Delivery of security events to the diagnostic ring and the audit adapter (audit-and-secrets.md §2) |
| ARCH | `Effect` variants `PickFile`, `OpenExternal`, `Clipboard`, `Store`, `Log`, `Job` | Effect egress gate for agents and bridges (REQ-SEC-007); execution of containment steps 7 to 10 |
| ARCH | `transition` §2.1 and runtime edge rules | Hook point for `authorize` (CI-SEC-02); commit order (CI-SEC-21) |
| ARCH | `err:app.internal` | Answer to a panic caught at the request boundary (ADR-1016) |
| DATA | `Id<T>`, `Project`, `Document`, `ContentHash`, canonical encoding (postcard, ordered maps), `MAX_OBJECT_BYTES`, `MAX_COMMAND_PAYLOAD_BYTES`, `MAX_DECODE_DEPTH`, `deny_unknown_fields` | Identity of scopes; hashes of tokens and audit records; decoder bounds (resource-limits.md §2) |
| DATA | The identifier-typed fields of every payload type, as a registry | Target fields (capabilities.md §4.3, AC-SEC-003.3) |
| PER | `BranchId`, branch name rules, the rule that permission commands write no revision | Target resolution (capabilities.md §4.3); scope of branch grants |
| PER | `owner_of(&ProjectState, AnyId) -> Option<OwnerRef>` and `project_of(&ProjectState, AnyId) -> Option<Id<Project>>`, covering every entity kind including library entries (rulings-r1 R13.3; the current PER text is REQ-PER-130 in `persistence/target-resolution.md`, and the library form is DEF-PER-R9-600, open) | Identifier resolution of §4.3 step 2, used as defined by R13.3 |
| PER | The promotion command `branch.fast_forward`, and the command namespaces `branch`, `history`, `revision` and `project` with their verbs | Rewrite and promotion classification (capabilities.md §4.2) |
| PER | REQ-PER-001, REQ-PER-003, REQ-PER-010, REQ-PER-011, REQ-PER-013, REQ-PER-015, REQ-PER-023, REQ-PER-094; `err:store.corrupt`, `err:store.unsupported_format`; `REVISIONS_PER_DOCUMENT_MAX` retention | Persisted-data mitigations TH-21 and TH-22; the PER codes of resource-limits.md §5; the revision ceiling of §2.5 |
| MCP | `type:AgentSession` with the recorded `ScopeArg` of its `agent.open` (CI-SEC-08), `type:AuditEntry` (written by the host itself, ADR-0810), `cmd:agent.open`, `cmd:agent.close` | Agent profile application (G8), session scope for `agent.close` (capabilities.md §4.2), audit payload. There is no audit-append command (ADR-0810, ADR-1018) |
| MCP | Streamable HTTP endpoint paths and methods; pairing steps 1 to 9 of hosting.md §4.3; the `pair` frame body with the pairing token | Edge rules (host-hardening.md §3, §4) |
| MCP | Frame size limit 4 MiB; `IdleTimeout` as a close reason of the agent session (value of `AGENT_TOKEN_IDLE_MS`, host-hardening.md T6) | Limits and expiry |
| MCP | The text forms `ppt_` (Pairing), `ags_` (Agent, agent-sessions.md §2.2) and `mct_` (Discovery bearer, security.md §4.2) as MCP states them; the text form `ccr_` (CLI credential) is owned by SEC (host-hardening.md §2.1, §2.4) | Token formats; MCP lists the four forms of TokenKind, with no other text form |
| PXL | §10 limits of `pxl-chunks.md`; error codes `sprite.format_limit_exceeded`, `sprite.format_zlib`; the GIF code of `png-gif.md`; a closed table of every ancillary PNG chunk and GIF extension label, each marked skippable or refused (DEF-PXL-R1-703) | Owner codes of refusals (resource-limits.md §5); skip rule P9 of untrusted-input.md |
| PXL | The closed list of palette file formats accepted by palette import (U13) | Input list of untrusted-input.md §1 |
| PXL | `png-gif.md` §5 limits, PNG error `sprite.format_png_invalid` | Same, for PNG and GIF |
| EXP | Export root configuration, `cmd:export.*` names, the `file` frame command | Export containment (filesystem-scope.md). Archive input is withdrawn for version 1 (ADR-1020), so EXP names no archive code |
| SYN | `GenError`, `ResourceLimits`, `GenerationOutput`, the generator error code for fuel exhaustion; a synthesis source ceiling of `SYN_SOURCE_BYTES_MAX` (16 MiB) and the parse error code | Fuel ceiling `GENERATOR_FUEL_MAX` (CI-SEC-12); parser charges (resource-limits.md §3.1) |
| PLAT | `platforms/technology-baseline.md` pins (toolchain, `wasm-bindgen`, `cargo-deny`, `cargo-vet` versions), private data, audit and credential directories, file ACL and mode rules, browser CSP delivery with the listener port, wasm import list, `--max-memory` link flag, the monotonic clock source, the clipboard decoders of U14 | Platform properties (supply-chain-and-wasm.md, host-hardening.md §2, audit-and-secrets.md §2.3) |
| PERF | `DERIVED_BUDGET_BROWSER`, `DERIVED_BUDGET_NATIVE` (256 MiB, 1 GiB), workload `WL-MCP` (4096 children) | Browser memory bound inside the 2 GiB maximum; session derived-byte ceiling; cost bound of authorize (grants.md §4) |
| UI | Preferences file keys `pairing.origins`, `pairing.port`, `pairing.token_ttl_ms`, `export.root`, `policy` (renamed from `pairing.token_ttl`, audit-and-secrets.md §3); the policy validation of `set_policy` on load | Non-secret configuration; read-only display of grants; the `ui:` controls for revoke and revoke_all requested in DEF-UI-R1-402 |
| AUTO | CLI names `eidovra permission …` and `--capability` values in capability text form (ADR-1001); no `--actor` option (ADR-0811); the run's actor comes from the credential rule of ADR-1010 and ADR-1017 (`cli` or `cli-unauthenticated`; a remote SDK client is an agent session, ADR-0817); the CLI credential presented in the `Authorization` header and read from `cli.key` or `EIDOVRA_CLI_CREDENTIAL`; file writes through `contain_text` and `contain_fs` with an `ExportWritten` record (DEF-AUTO-R1-025); the exit code of `err:permission.actor_not_permitted` | Surfaces of permission commands; CLI trust and containment |
| VER | `eidovra-conformance` test drivers, fuzz harness with every target of untrusted-input.md §4, the step-bound reader of ADR-1016, `catch_unwind` harness, corpus manifest, the gate that runs cargo-deny and cargo-vet, the registry test of target fields | Test methods and gate (tests.md, untrusted-input.md §4) |

## Provides

| Consumer | SEC identifier | What is provided |
|---|---|---|
| ARCH | `type:Capability`, `type:CapabilityGrant`, `type:Permission`, `type:PermissionState`, `type:ActorTrust`, `type:ConnectionKind` | The capability model, the connection kinds and the state field of CI-SEC-03 |
| ARCH | `fn authorize`, `fn authorize_query`, `fn authorize_effects`, `fn required_permissions`, `type:PermissionError`, `fn covers`, `fn scope_covers`, `fn resolve_actor` | Checks called by transition (and `authorize_query` by query); pure, no I/O |
| ARCH | `fn contain_text` (core), `fn contain_fs` (boundary), `type:RootId`, `type:TextPath`, `type:ContainedPath`, `type:PathIntent`, `type:CanonicalRoot`, `type:PathRule` | Path containment for every file write (ADR-1013) |
| ARCH, MCP, AUTO | `permission` namespace: `cmd:permission.grant`, `cmd:permission.revoke`, `cmd:permission.revoke_all`, `cmd:permission.apply_profile`, `cmd:permission.set_policy`; `qry:permission.actor`, `qry:permission.check`, `qry:permission.policy` | Commands and queries of the namespace (permission-commands.md) |
| ARCH, MCP, AUTO | `err:permission.denied`, `err:permission.invalid_capability`, `err:permission.invalid_scope`, `err:permission.actor_is_base`, `err:permission.actor_not_permitted`, `err:permission.grant_not_found`, `err:permission.actor_not_found`, `err:permission.unknown_profile`, `err:permission.policy_invalid`, `err:permission.invalid_name`, `err:permission.limit_exceeded`, `err:permission.token_invalid`, `err:permission.token_expired`, `err:permission.token_used`, `err:permission.origin_refused`, `err:permission.host_refused`, `err:permission.replay_detected`, `err:permission.bind_refused`, `err:permission.path_refused`, `err:permission.content_type_refused` | Error catalogue of the area (permission-commands.md §5) |
| MCP | Capability text names of ADR-1001; profiles `author`, `reviewer`, `exporter` and `bridge` of capabilities.md §9; the profile exclusions (`Read(permission)`) | Tool-to-capability mapping (security.md §2 and §3 to be updated, CI-SEC-06) |
| MCP, CLI | `ScopeArg` and `ScopeRecord` JSON shapes; `TokenRecord`, `TokenKind`, `TokenExpiry` and `EdgePolicy` rules; `BridgeState` | Scope argument; edge checks; bridge actor |
| EXP, render, store adapters | `contain_text`, `contain_fs`, `CanonicalRoot`, `ContainedPath`, `PathIntent`, `PathRule` | Path containment for every file write |
| PER, EXP, DATA, MCP, SYN, all parsers | Ceilings and fuel rules of resource-limits.md, `PARSE_FUEL_MAX`, the session ceilings of §2.5, the refusal mapping of §5 | Limits every decoder and session uses |
| VER | TEST-SEC identifiers (tests.md) and the fuzz targets of untrusted-input.md §4 | Test plan |
| ARCH | `type:PairingStatus` (host-hardening.md §4.2), the `pairing` field of `type:HostSnapshot` (runtime.md) | Plain data with the field types of ADR-0144 point 1 (`u64`, `Timestamp`, `SmolStr`, `Vec`), compiled in `eidovra-ui-model` (ADR-0144; DEF-SEC-R5-302) |
| ARCH, PLAT, UI | `SecurityAuditRecord`, `AuditPayload`, `SecurityEvent` (15 variants, including `CliRun` and `TrustedCall`), `DenialOrigin`, `ClockKind`, audit file rules, the flush and commit order (A5 to A7); `fn denial_record` and `fn denial_query_record` (grants.md §4.2) | Audit chain and events; the AuthorizationDenied record of each refusal |
| all areas | Rules P1 to P12, E1 to E5, and the secret rules S1 to S6 | Obligations of every parser and every boundary |
| MCP, UI, AUTO | `type:UntrustedText` and rule REQ-SEC-035 | Marking of user-authored free text in agent-visible results |

## Contract issues

| ID | Contract | Issue | SEC position |
|---|---|---|---|
| CI-SEC-01 | ARCH runtime.md (rule: "the core never checks grants") | Commands must be checked by the core for the pure check to be replayable and testable as data (ADR-1000). | SEC refines the rule: commands are checked in transition with `authorize`; queries are checked at the edge with `authorize_query`. No I/O decides. Decision requested from ARCH. |
| CI-SEC-02 | ARCH transition §2.1 (envelope checks 1 to 4) | No step checks permissions. | Add check 5: `authorize(state, env)` after check 4 and before dispatch, for both modes (ADR-1000, REQ-SEC-002). |
| CI-SEC-03 | ARCH state-model §2 `SessionState` | `SessionState` has no field for grants. | Add `pub permissions: PermissionState` (SEC type). Grants are session state, not persisted; the policy is loaded from preferences at start. |
| CI-SEC-04 | ARCH queries.md `QueryRequest` | A bare `QueryRequest` carries no actor, so it cannot be checked by `query`. | ARCH wraps it in `QueryEnvelope { actor, request }`; `query` calls `authorize_query(&AppState, &QueryEnvelope)` and takes the actor from the envelope (grants.md §5). |
| CI-SEC-05 | ARCH crate graph §2 and §3 | `eidovra-core` does not depend on `eidovra-security`; transition needs `authorize`; DEF-ARCH-R1-902 records a cycle risk. | Add the dependency in one direction; `eidovra-security` holds the pure rules over core types through a layout ARCH chooses (DEF-ARCH-R1-902 is ARCH's). |
| CI-SEC-06 | MCP security.md §2 and §3 (capability names and profiles) | MCP's names mix patterns and its exporter profile differs from capabilities.md §9. | Adopt the canonical names of ADR-1001 and the profiles of capabilities.md §9. MCP updates its tables. |
| CI-SEC-07 | MCP hosting.md §4.3 (bridge frames) | Frames carry no sequence number (ADR-1003 and host-hardening.md §4.3 R1). | MCP adds `seq` to every browser-to-host frame after `paired`. |
| CI-SEC-08 | MCP agent-sessions.md §2, §4 (`granted_capabilities`) and the session record | The agent record stores a second copy of grants, and no recorded scope. | The grant set of an agent is `PermissionState`; `AgentSession` shows a derived view and records the `ScopeArg` of its `agent.open` (used by G8 and by `agent.close`). |
| CI-SEC-09 | MCP security.md §5 (F-2, F-3: `err:agent.invalid_arguments`) | Path refusals have two codes (DEF-MCP-R1-048). | Path containment failures return `err:permission.path_refused`; MCP argument-shape errors stay `err:agent.invalid_arguments`. |
| CI-SEC-10 | MCP security.md §4 (token format) | Token format is MCP-owned; SEC adds the hash, expiry and carriage rules. | MCP keeps the text formats `ppt_`, `ags_` and `mct_` (security.md §4.2); `ccr_` is SEC's CLI credential form. CI-SEC-22 covers carriage. |
| CI-SEC-11 | PER (branch and project resolution, entity owner) | `owner_of` and `project_of` are not named by PER. | PER provides `owner_of(ProjectState, Id<T>)` for every entity kind T and `project_of(document)`, or ARCH's session provides the project of each open document. Decision requested from PER. |
| CI-SEC-12 | SYN `ResourceLimits` | SYN's defaults are not yet fixed; SYN has no source ceiling. | SYN's default generator fuel must not exceed `GENERATOR_FUEL_MAX`, its charging must follow §3.1, and SYN adopts `SYN_SOURCE_BYTES_MAX` (16 MiB). |
| CI-SEC-13 | PXL `png-gif.md` | The GIF code, limit table, and the closed table of ancillary chunks and extension labels are not in the security mapping (DEF-PXL-R1-703). | PXL names the GIF code, confirms the ceilings of §2.2 and provides the closed table. |
| CI-SEC-14 | EXP | Archive reader and error code are not yet defined. | EXP adopts resource-limits.md §4 and names its code. |
| CI-SEC-15 | PLAT | Platform pins, CSP delivery with the listener port, `--max-memory` flag, directory and credential ACLs, monotonic clock source, clipboard decoders. | PLAT states the mechanisms; SEC fixes the values (supply-chain-and-wasm.md, host-hardening.md §2, audit-and-secrets.md §2.3). |
| CI-SEC-16 | VER | The corpus manifest, the fuzz harness with the targets of untrusted-input.md §4 (the set of verification/fuzzing.md §2), the step-bound reader and the registry test. | VER creates the targets of untrusted-input.md §4. |
| CI-SEC-17 | ARCH enforcement-lints | `forbid(unsafe_code)` in the listed crates must be a lint check; the core-has-no-fs-API check of REQ-SEC-015 (AC-SEC-015.3). | ARCH adds the checks (archlint); SEC requires them. |
| CI-SEC-18 | AUTO cli.md (`agent open --capability`, `--actor`) | CLI capability values must use the ADR-1001 text; `--actor` is restricted (ADR-1010). | AUTO uses the canonical text and the restriction; `Capability::parse` is the only parser. |
| CI-SEC-19 | ARCH transition §2.1 check 4 (stale command id, returns `err:app.stale_command_id` with the last id of the named actor) | Check 4 runs before `authorize` (CI-SEC-02), so an unauthorized caller can read the last command id of any actor name (DEF-SEC-R1-033). | ARCH places `authorize` before check 4, or check 4's details carry no id for a caller that fails `authorize`. |
| CI-SEC-20 | ARCH runtime (connection to actor) | No rule says which actor each connection kind maps to (DEF-SEC-R1-008, DEF-SEC-R1-009). | The boundary maps each connection to one `ActorId` as capabilities.md §3.1 states, and never produces a reserved name for another connection. The core takes the name as data. |
| CI-SEC-21 | ARCH runtime (commit order) | The runtime must commit the new session state only after the audit append of the security record succeeds (ADR-1015, rule A7). | ARCH adds the commit order to the runtime rules. |
| CI-SEC-22 | MCP agent-sessions.md §2.2 and §8, and security.md §4 (token derivation and carriage) | MCP derived the agent token with the context `eidovra.agent-token.v1`, passed it as the `agent_session` tool argument and kept a digest of its own (DEF-SEC-R1-018, DEF-SEC-R3-501). | Per ADR-0815 decisions 1 to 3: over Streamable HTTP the agent token travels only in the `Authorization: Bearer` header (host-hardening.md T7, T8); no tool has a session argument; every MCP token hash is `blake3::derive_key("eidovra.token.v1", ...)` and is stored as the SEC `TokenRecord`. The `TokenRecord` of kind `Agent` carries the session's actor and kind `Discovery` carries `bootstrap` (host-hardening.md §2.1). The `TokenKind` text forms are `ppt_` (Pairing), `ags_` (Agent), `mct_` (Discovery) and `ccr_` (Cli), as agent-sessions.md §2.2 and security.md §4.2 state; `mcd_` is withdrawn. Stdio has no header; its binding is host-hardening.md T10. |
| CI-SEC-23 | MCP agent-sessions.md §8 (`agent.open` algorithm) | Step 2 checks only that the granted set is a subset of the requested set; no scope and no comparison with the opener's grants (DEF-SEC-R1-002). | MCP adds rule G8 (opener covers each granted capability at a covering scope), requires the child's `ScopeArg`, rejects a Host scope for an agent (G9), and applies G8b for bootstrap connections. |
| CI-SEC-24 | MCP hosting.md §4.5 (`file` frames) and §4.2 (pairing options) | A `file` frame and a pairing token need a project and a bridge actor (DEF-SEC-R1-009). | MCP passes the project chosen at pairing into the pairing token record (host-hardening.md §4.2) and processes each `file` frame as an export command under the `bridge` actor. |
| CI-SEC-25 | UI preferences (`pairing.token_ttl`, the policy file) | Preference keys and Rust field names differ (DEF-SEC-R1-038). | UI uses the keys of audit-and-secrets.md §3 (`pairing.token_ttl_ms` and the others). |
| CI-SEC-26 | DATA identifier registry (identifiers.md §8, field annotations) | No annotation marks user-authored text, so REQ-SEC-035 and AC-SEC-035.1 have no field list (DEF-SEC-R7-508). | DATA adds the `user_authored` field annotation (DEF-DATA-R7-905). |
| CI-SEC-27 | ARCH transition.md §2 (step order, effect list) | No step runs the effect egress check of grants.md §4.1 (DEF-SEC-R7-503). | ARCH runs `authorize_effects` after the handler and before commit, in both modes (DEF-ARCH-R7-901). |
| CI-SEC-28 | PLAT `ClipboardRequest` and the effect table | The read variant of a clipboard request is not named, so the egress check cannot name it (DEF-SEC-R7-503). | PLAT names the read variant (DEF-PLAT-R7-906). |
| CI-SEC-29 | ARCH architecture/_interfaces.md, SEC row | It gave `authorize_query(&AppState, &QueryRequest) -> Result<(), QueryError>` at step 2 (DEF-SEC-R7-510). ARCH now gives `authorize_query(&AppState, &QueryEnvelope) -> Result<(), QueryError>` (DEF-ARCH-R7-104), the signature of grants.md §5. | None remaining: every SEC document uses the `QueryEnvelope` signature. |
| CI-SEC-30 | ARCH error catalogue (`job` namespace) | No job fuel-exhaustion code exists for `TOOL_FUEL_MAX` (DEF-SEC-R7-505). | ARCH defines the code, with details `charged` and `budget` (DEF-ARCH-R7-903). |

## Round-2 status of contract issues

Recorded by the round-2 integrator (integ-r2-sec). "resolved" means the SEC side is made and cites the evidence; "owner" names the area that must still act.

| ID | Status | Evidence |
|---|---|---|
| CI-SEC-01 | resolved | rulings-r1 R2.3; grants.md §4; transition.md §2 step 1 |
| CI-SEC-02 | resolved | rulings-r1 R2.3; transition.md §2 step 1 |
| CI-SEC-03 | resolved | state-model.md `SessionState.permissions` |
| CI-SEC-04 | resolved | rulings-r1 R2.2; grants.md §5; queries.md §1 |
| CI-SEC-05 | resolved | ADR-0130: `authz` in `eidovra-core`; `eidovra-security` holds data and grant functions |
| CI-SEC-06 | owner: MCP | MCP adopts capabilities.md §2, §8.1, §9, including `branch.merge` and `destructive.confirm` (ADR-1017); DEF-MCP-R2-791 |
| CI-SEC-07 | owner: MCP | bridge `seq` field, host-hardening.md §4.3 |
| CI-SEC-08 | owner: MCP | agent-sessions.md §2 and §8; DEF-MCP-R2-792 |
| CI-SEC-09 | owner: MCP | path refusals use `err:permission.path_refused` (permission-commands.md §5) |
| CI-SEC-10 | owner: MCP | token text forms, host-hardening.md §2.1 |
| CI-SEC-11 | resolved (round 11) | Round 11 check: PER's AC-PER-118.1 (library-scope.md) gave (until ADR-1560) a library-scope refusal to an agent holding the project-scope grant and `err:permission.denied` otherwise; since ADR-1560 an agent holding the grant is accepted, the order of capabilities.md §4.3 step 2 (DEF-PER-R9-601 closed on PER's side); `project_of_library` is named in target-resolution.md (DEF-PER-R9-600). Branch identifiers resolve to their own document (DEF-SEC-R11-501). Earlier evidence: `persistence/target-resolution.md` REQ-PER-130 (AC-PER-130.1 to AC-PER-130.3, TEST-PER-130) defines the owner index and the document and project lookups; `capabilities.md` §4.3 step 2 uses the R13.3 forms. Previous status text: `persistence/target-resolution.md` REQ-PER-130 (AC-PER-130.1 to AC-PER-130.3, TEST-PER-130) defines the owner index and the document and project lookups; `capabilities.md` §4.3 step 2 now uses the R13.3 forms `owner_of(&ProjectState, AnyId)` and `project_of(&ProjectState, AnyId)`, with the library-entry step stated once. Open with PER: the R13.3 signatures and the library form (DEF-PER-R9-600), and the refusal order of library commands (DEF-PER-R9-601) |
| CI-SEC-12 | owner: SYN | `GENERATOR_FUEL_MAX`, resource-limits.md §3.2 |
| CI-SEC-13 | owner: PXL | DEF-PXL-R1-703 |
| CI-SEC-14 | resolved (round 11) by ADR-1020 | No archive (zip) input in version 1. resource-limits.md §4 and §5, REQ-SEC-021 and AC-SEC-021.1 are withdrawn; untrusted-input.md U5 and `fuzz_archive_read` are withdrawn. EXP has no archive reader to name (DEF-SEC-R11-505) |
| CI-SEC-15 | owner: PLAT | platform pins and ACLs, supply-chain-and-wasm.md, host-hardening.md §2. Open for round 11: the CSP delivery mechanism of the host-served page, `X-Frame-Options` and the `--max-memory` link flag (ADR-1021, DEF-PLAT-R11-900) |
| CI-SEC-16 | owner: VER | fuzz harness, untrusted-input.md §4 |
| CI-SEC-17 | owner: ARCH | archlint; the emitted crate roots carry the unsafe lint (ADR-0015) |
| CI-SEC-18 | owner: AUTO | ADR-0811 removed `--actor`; capability text per ADR-1001 |
| CI-SEC-19 | resolved | rulings-r1 R2.3; transition.md §2 step 1 places `authorize` before check 4 |
| CI-SEC-20 | resolved | capabilities.md §3.1 connection actors, host-hardening.md §4.2 |
| CI-SEC-21 | resolved | rulings-r1 R2.4; audit-and-secrets.md A7 |
| CI-SEC-22 | owner: MCP | SEC side resolved in round 4 (DEF-SEC-R3-501): carriage T7 and T8, `TokenRecord` keyed by `eidovra.token.v1` (T2), stdio binding T10, ADR-0815 decisions 1 to 3; DEF-MCP-R2-793 |
| CI-SEC-23 | owner: MCP | grants.md §2 G8, G8b, G9 and §4 step 5; rulings-r1 R7.2; DEF-MCP-R2-792 |
| CI-SEC-24 | owner: MCP | pairing project in the token record, host-hardening.md §4.2 |
| CI-SEC-25 | owner: UI | preference keys, audit-and-secrets.md §3 |
| CI-SEC-26 | resolved (round 9) | REQ-SEC-035, AC-SEC-035.1 and TEST-SEC-062 read the registry key `user_authored` of each type (data-model/annotations.md section 2); DATA's six fields are annotated. The owners' remaining annotations are raised as DEF-PXL-R9-602, DEF-EDIT-R9-603 and DEF-PER-R9-604 |
| CI-SEC-28 | resolved (round 9, by PLAT) | platforms/types.md section 1 names `ClipboardRequest::Read(ClipboardKind)` and `reads_clipboard`; grants.md section 4.1 step 2 cites it |
