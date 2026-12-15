# MCP interfaces

Owner: MCP. Index: [index.md](index.md). This file lists what MCP needs from other areas, what MCP
provides, and the contract issues found. MCP does not define other areas' types; it references them by
the names their owners give.

## Consumes

| Owner | Identifier or name | What MCP needs |
|---|---|---|
| ARCH | `type:Command`, `type:CommandEnvelope`, `type:ExecutionMode`, `type:Precondition`, `type:CommandError`, `type:ErrorCode`, `type:ErrorDetails`, `type:PathSegment`, `type:CommandId`, `type:ActorId` | Envelope, command enum, error model (commands.md) |
| ARCH | `type:QueryRequest`, `type:QueryResult`, `type:QueryError`, `qry:app.status`, `qry:job.get`, `qry:job.list`, `qry:diag.records` | Queries behind resources and tools (queries.md, diagnostics.md) |
| ARCH | `cmd:txn.apply`, `cmd:app.quit`, `cmd:job.cancel`, `cmd:app.tick`, `cmd:effect.result`, `cmd:diag.record` | Transaction, host-only commands (commands.md, effects-jobs.md). `cmd:txn.apply` is flat: a nested transaction is `err:txn.nested_transaction` (ADR-0101) |
| ARCH | `err:txn.nested_transaction`, `err:txn.too_many_commands` | Batch and transaction refusals of generic-tools.md §2 |
| ARCH | `type:EffectDescription`, `fn describe_effects` | Dry-run effect lists (effects-jobs.md §1.2) |
| ARCH | `type:DomainEvent` (`CommandApplied`, `JobChanged`, `TimerFired`, `Lagged`, `Owned`) | Subscriptions and notification coalescing (domain-events.md §2) |
| ARCH | `type:JobRecord`, `type:JobStatus`, `type:Progress`, `type:JobId`, `JobKind::Compile`, `JobKind::CanonicalRender` | Progress and job resources (state-model §2, effects-jobs.md §3) |
| ARCH | `type:AppState`, `type:SessionState` field `agent_sessions: OrdMap<ActorId, AgentSession>` | Storage of agent sessions in the session layer (state-model §2); the host keeps `SessionState`, not `ProjectState`, for browser-hosted projects (hosting.md R-2) |
| ARCH | Runtime rules R1 (one turn), R4 (dry run is a preview only; the preview slot is outside `AppState`), R5 (queries answered in a turn) | Consistency of reads and dry runs (runtime.md §2). Owner to confirm the placement of the preview slot (runtime R4) |
| ARCH | `type:Seed`, `fn draw_unit_f64` | None directly; MCP draws its session tokens from OS entropy at the host, never from the core (contracts §12) |
| ARCH | Emission of the command and query registry, with the `host_filled` marks and the `NAMES` table, from the Noema definitions (ADR-0015) | Tool generation (commands.md §1.2); CI-MCP-05 |
| ARCH | Crate row `eidovra-sdk` (library, no runtime) | The SDK transport of automation/sdk.md is inside that crate (CI-MCP-07) |
| ARCH | `QueryEnvelope { actor, request }` and the rule that `query` authorizes it as data (rulings R2.2) | Every MCP query call (generic-tools.md §5) |
| ARCH | `SessionState` per-actor branch binding for `(actor, document)` (rulings R4.2) | Agent branches without checkout (agent-sessions.md §5.1). Replaces the checkout composition of earlier drafts |
| DATA | `type:ContentHash`, `type:ReplicaId`, `type:Timestamp`, `type:Id`, `type:ProjectState` (`id_counters`), `fn project_content_hash` | Hashes, replicas, ids, precondition checks |
| DATA | `type:NormalisedContentHash` and `NormalisedContentHash::of(state, project, replica)` (data-model/identity-normalised.md, REQ-DATA-036, ADR-0221) | Replay equality (agent-sessions.md §7.2, AC-MCP-043.2) |
| DATA | `cmd:asset.*`, `cmd:asset.set_export_metadata`, `cmd:validate.*`, `qry:validate.asset`, `qry:validate.document`, `qry:validate.project`, `qry:asset.*`, `type:ValidationReport` | `validate`, asset resources, and the export metadata field `ExportMeta.acceptance` (EXP compile-pipeline.md, `AcceptanceState::Accepted`; ADR-0208) |
| DATA | Id text form and prefixes (identity.md §2, prefixes.md) | Resource URIs (resources.md §1) |
| DATA | JSON encoding rules of serialization.md (decimal strings above 2^53, deny_unknown_fields) | Canonical JSON of tool results |
| PER | `type:BranchId`, `type:RevisionId`, `cmd:branch.fast_forward`, `fn head_of`, `qry:branch.list`, and the branch creation of `agent.open` as a ref change in its transition (DEF-PER-R7-868 asks PER to confirm that a ref change may be an effect of another command) | Agent branches, head reads, promotion (agent-sessions.md §5, §7, §8). MCP does not use `cmd:branch.checkout` or `cmd:branch.create` (rulings R4.2) |
| PER | `qry:revision.diff`, `qry:revision.get`, error codes `revision.not_found`, `branch.head_moved`, `branch.not_fast_forward`, `branch.checked_out_by_agent` | `compare_revisions`, `promote`, branch conflicts |
| PER | Branch attribution: a revision is recorded on the branch bound to the envelope's actor (rulings R4.2) | Undo and history of agent branches (agent-sessions.md §5.1) |
| PER | Revision rule: one revision per successful top-level command that changes a project; undo grouping of `txn.apply` | Undo behaviour of every generic tool |
| PER | Default branch name `main`; branch name rules; reserved prefix `agent/` | `base_branch` default and `branch_name` host filling |
| SEC | `type:Capability`, `type:CapabilityGrant`, `cmd:permission.*`, `qry:permission.*`, grant policy evaluation, error `err:permission.denied` (no details reach the caller, rulings-r1 R2.3; the capability is in the audit record only) | Capability filtering, grants, refusals (security.md §2–§3) |
| SEC | `err:permission.denied` with `reason = "destructive_not_allowed"` (MCP-owned reason string, no other detail) | security.md §3.2 |
| SEC | Capability names `read.<ns>`, `write.<ns>`, `write.permission` for `permission.grant`, `branch.promote`, `export.unaccepted`, `host.clock`, `host.effects`, `host.audit`, `host.user` as in security/capabilities.md | The names MCP maps tools to (security.md §2). `host.audit` is held by the host and is not reachable through any command (agent-sessions.md §6) |
| SEC | Profiles `author`, `reviewer`, `exporter` as policy data; `author` does not contain `branch.promote` | Default grant policy (security.md §3) |
| SEC | Installation of session grants inside the `agent.open` transition (CI-MCP-09), and authority of the `bootstrap` actor for `agent.open` alone, including the creation of its `agent/...` branch in the same transition (rule G8b) | Session creation (agent-sessions.md §3.1, §8). Requested as DEF-SEC-R7-860. Open |
| SEC | Threat list T1–T11 cross-check | Security review of MCP (security.md §6) |
| REN | `type:RenderBinding`, `cmd:render.binding_create`, `cmd:render.canonical`, `cmd:render.request_preview` (generated tool `render_request_preview`, not a generic tool name; tool-generation.md §2.3), `qry:render.cache_status`, `qry:render.inspect_pixel`, `CanonicalRender` job input and output bytes, `err:render.not_found`, `err:render.invalid_time`, `err:render.limit_exceeded`, `err:render.too_large` | `render_preview` (generic-tools.md §7), render resources (resources.md §1.2) |
| REN | `cmd:render.canonical` takes a binding, not a free view (the view is a field of the binding); its `frames` argument is the frame of the binding's `frame_range` | `render_preview` input `binding` and `frame` |
| PHY | `cmd:sim.init`, `cmd:sim.step { count }`, `cmd:sim.play`, `cmd:sim.pause`, `cmd:sim.stop`, `cmd:sim.reset`, `SimReceipt::Stepped`, `SimReceipt::JobStarted`, `JobKind::SimRun`, `err:sim.not_initialised`, `err:sim.limit_exceeded`, `type:SimRecording`. PHY defines no single run command; `simulate` composes init and step | `simulate` (generic-tools.md §10) |
| EXP | `cmd:export.compile` with payload field `include_unaccepted` (boolean, default false), `cmd:export.write`, `type:ExportProfile`, `type:ExportManifest`, `JobKind::Compile` input and output, export directory configuration, `err:export.*` | `export` (generic-tools.md §12), export containment (security.md §5) |
| EXP | Written path base: export-relative paths in `ExportManifest` entries | `written` of `ExportResult` (security.md F-2) |
| PLAT | Data and discovery directories (Windows, macOS, Linux), file permission rules, shutdown signal handling | Discovery file (security.md §4.1), hosting §2.3 |
| PLAT | Key `mcp.allow_destructive`, host-wide, in `host-config.json` (platforms/native-host.md section 10.2, ADR-0921), default false, load and validation owned by PLAT | Destructive refusal default (security.md §3.2, AC-MCP-048.1). Closed: PLAT names the store and MCP cites it |
| PLAT | `platforms/technology-baseline.md` pins: `rmcp`, `tungstenite`, `web-sys` WebSocket API, `schemars`, `blake3` versions | Build (ADR-0001 baseline) |
| PLAT | `eidovra-platform-web` WebSocket and fetch APIs, browser capability matrix | Pairing bridge (hosting.md §4–§5) |
| UI | `ui:panel.mcp_operations` (panel), `ui:statusbar.app` (connection state indicator) | Native MCP panel content (hosting.md §8); the panel reads `qry:agent.bridge` and writes `cmd:agent.pair_browser` and `cmd:agent.unpair_browser` |
| UI | the optional help-menu entry requested in DEF-UI-R2-676 (not defined by UI; MCP needs no identifier for it) | An optional help-menu entry that opens `ui:panel.mcp_operations` |
| UI | Human session ActorId `user` and the wrap of human commands with the `user` branch (agent-sessions.md §5.1) | Consistency of human and agent envelopes |
| UI | An agent-branch indicator and an export confirmation dialog | Visibility of agent edits and of exports (hosting.md §8) |
| SCN | `reference-scenarios/SCN-05-autonomous-mcp.md` and its parts 2 and 3, the autonomous MCP workflow scenario, are the single acceptance source (steps 1 to 22 and 6a, failure rows F1 to F9) | worked-session.md maps each step and failure row to the MCP tool, requirements and tests (REQ-MCP-051). Where they differ SCN-05 governs; the differences are DEF-SCN-R8-602 |
| VER | `eidovra-conformance` JSON-RPC driver for mcp-contract tests; golden-image harness; fuzz target for path containment; property harness | Test methods of tests.md |
| ASE | Part D (CLI-facing file options and sprite sheet semantics), including the default sheet confirmation | pixel editor-equivalent option meanings used by `export` (automation/cli.md §4) |
| AUTO | CLI command names and `Surfaces` fields | The CLI surface lines of MCP commands (automation/cli.md) |
| IMPL | Work package for the MCP crate set | None yet |

## Provides

| Consumer | MCP identifier | What is provided |
|---|---|---|
| ARCH | `type:AgentCommand`, `type:AgentQuery`, `type:AgentQueryResult`, `type:AgentSession`, `type:AgentSessionView`, `type:CloseReason`, `type:AgentOpenPayload`, `type:AgentOpenResult`, `type:OpenOrClosed` (core, placed in `eidovra-agent`, ADR-0107) | The agent session record stored in `SessionState`, its commands and queries |
| ARCH, host | `type:AuditPage`, `type:AuditEntry`, `type:AuditOutcome` (host state, not a core crate; rulings R1.1) | Audit of agent calls. `AuditPage` is the host-answered result of `qry:agent.audit`, outside `QueryResult` (agent-sessions.md §6.1, §9) |
| ARCH | `type:McpToolDescriptor`, `type:ToolName`, `type:ToolTarget`, `type:ToolAnnotations` | The descriptor types (tool-generation.md) |
| ARCH, AUTO, SDK | `type:CommandOutcome`, `type:ExecutionModeText`, `type:McpErrorPayload`, `type:OpenOrClosed` | Outcome and error envelopes shared with the CLI and SDK |
| ARCH | `cmd:agent.open`, `cmd:agent.close` | Agent namespace commands (agent-sessions.md §8). There is no `agent.audit_append` command: audit entries are written by the host (agent-sessions.md §6.1) |
| ARCH | `qry:agent.session`, `qry:agent.sessions`, `qry:agent.audit` (host-answered) | Agent namespace queries (agent-sessions.md §9, §10) |
| UI | `cmd:agent.pair_browser`, `cmd:agent.unpair_browser`, `qry:agent.bridge` (host-only, hosting.md §8) | Browser pairing control and status of `ui:panel.mcp_operations` |
| SEC | No audit-append command is defined by MCP; SEC's `host.audit` command row (capabilities.md §4.2) must be removed (DEF-SEC-R2-671) | Audit writes stay host-internal (agent-sessions.md §6.1) |
| AUTO | Tool names (tool-generation.md §2) and the JSON result envelope (§4) | Mapping of CLI and SDK onto the same surface |
| SEC | The list of capability names used by MCP tools (security.md §2) | Required capabilities per tool; SEC confirms the names (CI-MCP-06) |
| VER | TEST-MCP-001 to TEST-MCP-059 (tests.md) | Test identifiers |
| SCN | Step map and failure-row map (worked-session.md §2, §3; REQ-MCP-051) | The MCP rules and tests behind each step of the autonomous MCP workflow scenario |
| PER, DATA, REN, PHY, EXP, UI | The generic tools `txn_execute`, `batch`, `dry_run`, `query`, `subscribe`, `promote`, `render_preview`, `compare_revisions`, `simulate`, `validate`, `export` | Fixed names (generic-tools.md, REQ-MCP-017) |
| all areas | Registry lints MCP-LINT-001 to MCP-LINT-009 (tool-generation.md §10) | Rules every area's `Surfaces` and payloads must satisfy |

## Contract issues

| ID | Contract | Issue | MCP position |
|---|---|---|---|
| CI-MCP-01 | contracts §9.1, ARCH crate graph §2.1 | `Command::Agent(AgentCommand)` needs the payload types of `agent.*`, which are defined in `eidovra-mcp`. That crate depends on `eidovra-core` (crate graph §3.1), so the variant would form a dependency cycle. **Resolved by rulings R1.1 (accepted).** `AgentCommand`, `AgentQuery`, `AgentSession`, `AgentOpenPayload` and the agent error enum live in `eidovra-agent` (crate graph §2.2, §3.1), which `eidovra-core` depends on; the handlers live in `eidovra-core`, and `eidovra-mcp` keeps descriptors, generation and the JSON envelopes. ADR-0802 records the proposal. |
| CI-MCP-02 | contracts §3 (session layer: active branch per document), ARCH `OpenDocument.branch` | Agents need several branches of one document to be active at once; one active branch per document serializes them. **Resolved by rulings R4.2.** `SessionState` binds `(actor, document)` to the active branch, and the envelope's actor selects it. The checkout wrapping of earlier drafts is withdrawn (agent-sessions.md §5.1). PER attributes each revision to the branch bound to the envelope's actor (persistence/_interfaces.md). |
| CI-MCP-03 | contracts §9.1 and §4 examples; ARCH commands.md §1.2 | Contracts give the tool name example `layer.create`; `Surfaces` in ARCH use `app_quit`, `txn_apply`. Dots are allowed by the MCP 2025-11-25 character rule but not by every model provider. **Resolved by rulings R7.1 and ADR-0800.** Underscore separator; namespaces contain no underscore (lint MCP-LINT-001; SEC's `Namespace::new` must match, DEF-SEC-R2-672). |
| CI-MCP-04 | contracts §8 and §4 (`Command::Tick`) | Already resolved by ARCH as `Command::App(AppCommand::Tick)` (CI-ARCH-04). | No change. |
| CI-MCP-05 | ARCH `eidovra-macros` and archlint | `#[mcp(host_filled)]` and the MCP-LINT rules must be recognized by the macro and by archlint. | The registry is emitted from Noema definitions (ADR-0015, rulings R1.4). The `host_filled` marks and the MCP-LINT rules are checked by the registry emitter; until then they are checked by MCP's own tests (TEST-MCP-012, TEST-MCP-016, TEST-MCP-047). |
| CI-MCP-06 | SEC | Capability naming (`read.<ns>` and `write.<ns>`) is proposed by MCP and must be confirmed. **Resolved by rulings R7.2.** SEC's ADR-1001 names and the profiles of capabilities.md §9 are canonical; security.md §2 and §3 use them. |
| CI-MCP-07 | crate graph §2.2 | No crate for the SDK; `eidovra-sdk` is needed by AUTO (automation/sdk.md). The row `eidovra-sdk` is in crate graph §2.2 (added by ARCH). Its dependency list there does not yet name `eidovra-mcp` (descriptors and JSON envelopes) or `eidovra-base`, which automation/sdk.md §2 needs (DEF-ARCH-R2-680). |
| CI-MCP-08 | MCP protocol 2026-07-28 | The newer MCP revision removes the handshake and protocol sessions and changes tasks and elicitation. | This design carries the agent session in the `Authorization` header and on stdio by connection binding, never in tool arguments (ADR-0815), so a migration changes transport code and header handling only (protocol.md §1). Supersession ADR required before adoption. |
| CI-MCP-09 | SEC `permission.grant` (needs `write.permission`), ARCH `agent.open` | The session's grants must exist before the session's first call, but `permission.grant` needs a `write.permission` capability that the bootstrap actor holds only for the open. The grants must therefore be installed inside the `agent.open` transition, by the same envelope that creates the session. | **Resolved by rulings R7.2.** `agent.open` installs the session's grants in its own transition under SEC rules G8, G8b and G9 (agent-sessions.md §3.1). Round 7 removed the bootstrap grants of `write.agent` and `write.branch`: the `bootstrap` actor holds nothing and is authorized by G8b alone (security.md §1). |

## Round 8 requests to other areas

Each row is an entry in `reviews/resolutions/r8-mcp.yaml` or an earlier open deficiency for the owner named. MCP has done its side and cites the identifier the owner must supply. The REN rename (DEF-REN-R7-861, now `cmd:render.request_preview`) and the DATA hash (DEF-DATA-R7-863, now `type:NormalisedContentHash`) are closed and have no row.

| Owner | Request | Identifier MCP cites | Entry |
|---|---|---|---|
| SEC | Confirm that rule G8b authorizes the creation of the `agent/...` branch inside `agent.open` (agent-sessions.md §3.1, §8 step 6), and that the `bootstrap` actor is never granted a capability | `cmd:agent.open` under G8b | DEF-SEC-R7-860 |
| ARCH | Record a host-answered query class outside `QueryRequest` for `qry:agent.audit` (agent-sessions.md §9, §10) | `qry:agent.audit` | DEF-ARCH-R7-862 |
| ARCH (principal, decisions/) | Mark ADR-0803 superseded in part by ADR-0818 and rulings R4.2 | `ADR-0818` | DEF-ARCH-R7-865 |
| ARCH | Define eviction for `last_command_per_actor` entries of closed sessions, or raise ACTORS_MAX (agent-sessions.md §3.4, AC-MCP-038.2) | `AGENT_SESSIONS_MAX`, `ACTORS_MAX` | DEF-ARCH-R7-866 |
| SCN | Conform SCN-05 step 2 and its preconditions to the single-command `agent_open` under the `bootstrap` actor (worked-session.md §4) | `cmd:agent.open` | DEF-SCN-R8-602 |
| PER | Confirm that the creation of an `agent/...` branch as a ref change inside `agent.open`'s transition is a PER effect without a revision (agent-sessions.md §8, step 6) and that it returns `err:branch.name_exists` | `agent.open` | DEF-PER-R7-868 |

The digest of TEST-MCP-031 and of security.md §4.2 is the named vector `<V-TOKEN-DIGEST>` in `vectors/token-digest.tsv`, generated by the reference implementation (rulings R13.1); MCP writes no digest value.

## Platform, security, testing of interfaces

Interfaces are Rust types and functions. Every MCP type that is part of a JSON result derives
`Serialize`, `Deserialize` and `JsonSchema` with `deny_unknown_fields`. No interface crosses a
boundary other than through the runtime inbox (runtime.md §1.1), the `EffectRunner`, the pairing
protocol (hosting.md §4) and the stdio and HTTP transports.
