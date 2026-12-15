# MCP — Model Context Protocol server

Owner: MCP (area code `MCP`, identifier range `REQ-MCP-001`–`999`, ADR range `0800`–`0849` shared with AUTO).
Files: [protocol.md](protocol.md) (protocol profile, JSON-RPC, pagination, progress, cancellation, limits),
[tool-generation.md](tool-generation.md) (tools generated from the registry), [generic-tools.md](generic-tools.md)
(composed tools), [resources.md](resources.md) (URIs and subscriptions), [agent-sessions.md](agent-sessions.md)
(identity, branches, concurrency, promotion, audit), [security.md](security.md) (capabilities, authentication,
threats), [hosting.md](hosting.md) (native, headless, browser pairing), [worked-session.md](worked-session.md)
(the autonomous MCP scenario, call by call), [expanded-surface.md](expanded-surface.md) (parity with the interface, discovery, contracts, previews, bulk), [tests.md](tests.md), [_interfaces.md](_interfaces.md).

Binding inputs: [contracts.md](../architecture/contracts.md) (highest authority), ADR-0003, ADR-0010, ADR-0011,
ADR-0102, ADR-0201, and the ARCH command and query model. Source: brief §15 and §21.

## 1. Purpose

MCP makes the whole application operable by an AI agent with the same authority, rules and results as a
person at the interface. The MCP server is a thin boundary: it turns tool calls into command envelopes and
query requests of the core, and it turns the core's results and errors back into MCP results. It contains
no domain logic and no second copy of any command.

## 2. Scope

In scope: the MCP protocol profile (revision 2025-11-25, §1 of protocol.md); generation of every command
and query into a tool; the generic tools; resources; agent sessions and their branches; concurrency and
promotion; audit; capability filtering; the native Streamable HTTP and stdio transports; browser pairing;
headless operation of the MCP host.

Out of scope: the command payloads and their semantics (owners); the CLI and SDK (AUTO); the UI panel
layout (UI); the capability model itself (SEC).

## 3. Responsibilities

1. Expose every `cmd:` and `qry:` identifier as one tool, generated from the registry (tool-generation.md).
2. Decode, authorize and envelope tool calls; report outcomes and errors as MCP results (protocol.md §5–§6).
3. Serve resources and subscriptions (resources.md).
4. Keep agent sessions with their identity, capability grant, branch, replica and audit (agent-sessions.md).
5. Provide the generic tools (generic-tools.md).
6. Host the transports and the browser pairing (hosting.md).

## 4. Explicit non-responsibilities

- MCP does not define domain behaviour. A tool's effect is the effect of its command, defined by its owner.
- MCP does not hold application state. The only state MCP writes is through commands (agent sessions live in `SessionState`).
- MCP does not run a scripting runtime of its own: scripts run in the application through `cmd:script.run` (ADR-1237), and an agent session may call it only when a user has granted it `write.script` (`editor/pixel-editor/parity-gaps/scripting.md` §1.5).
- MCP does not prompt a human for consent in version 1; consent is the configured capability policy (security.md §3). The one human confirmation in the design is the native app's dialog before a `user` manual grant of `export.unaccepted` (security.md §3.3, REQ-MCP-050), which the app owns, not MCP.
- MCP does not implement branch merging; version 1 promotion is fast-forward only (agent-sessions.md §7.2).
- MCP does not implement the MCP prompts, sampling or logging features (protocol.md §3).

## 5. Dependencies

| Area | Used for |
|---|---|
| ARCH | envelopes, commands, queries, transition, runtime turns, events, diagnostics (`_interfaces.md` Consumes) |
| DATA | ids, hashes, validation queries, canonical JSON |
| PER | branches, checkout, fast-forward, revision diff |
| SEC | capabilities, grant policy, refusal error |
| REN, PHY, EXP | render, simulate and export commands and jobs |
| PLAT | discovery directories, pinned crates, browser APIs |
| UI | native MCP panel; human session identity |
| AUTO | CLI and SDK share the envelopes and the result types of this area |
| VER | test driver and golden images |

## 6. Data structures

Defined in the files named in the table. Owned types: `AgentSession`, `AgentSessionView`,
`AgentOpenPayload`, `AgentOpenResult`, `AuditEntry`, `AuditOutcome`, `CloseReason`, `CommandOutcome`,
`ExecutionModeText`, `McpErrorPayload`, `McpToolDescriptor`, `ToolName`, `ToolTarget`,
`ToolAnnotations`, `OpenOrClosed`. The payload enums are `AgentCommand` and `AgentQuery`
(CI-MCP-01). The session record is in agent-sessions.md §1–§2 and the descriptor in tool-generation.md §1.

## 7. Public interfaces

- MCP endpoint (Streamable HTTP, `/mcp`) and stdio: protocol.md, hosting.md §2.
- Tools: generated (tool-generation.md) and generic (generic-tools.md).
- Resources: resources.md §1 templates.
- Pairing endpoints `/v1/hello` and `/v1/bridge`: hosting.md §4.3.
- Rust: `eidovra-mcp` `generate_tools(&Registry) -> Vec<McpToolDescriptor>`; `eidovra-mcp-host` `serve(config)`.

## 8. Functional transformations

| Input | Output |
|---|---|
| Registry (identifiers, payload types) | Tool descriptors (tool-generation.md §1–§4) |
| `tools/call` arguments + agent session | `CommandEnvelope` or `QueryRequest` (tool-generation.md §5–§6) |
| `CommandOutcome`, `CommandError`, `QueryResult`, `QueryError` | MCP result objects (protocol.md §5–§6) |
| Job records and progress | `notifications/progress`, `status: running` results (protocol.md §7) |
| Domain events | `notifications/resources/updated`, `notifications/tools/list_changed` (protocol.md §9) |
| Every agent call | One `AuditEntry` (agent-sessions.md §6) |

## 9. Algorithms

Name derivation (tool-generation.md §2.1–§2.2), argument decoding (§5), branch binding per actor
(agent-sessions.md §5.1), precondition two-step (agent-sessions.md §5.2), cursor paging (protocol.md §4),
pairing handshake (hosting.md §4.3), path containment (security.md §5). Each is stated as numbered steps
in its file.

## 10. State transitions

Agent session: `Open → Closed(reason)`; no other transition (agent-sessions.md §3). Pairing: `Issued →
Used` or `Issued → Expired`; one bridge per host (hosting.md §4.4 R-5). Tool call: `Received → Decoded →
Applied | Rejected | Cancelled → Audited → Responded` (protocol.md §8, agent-sessions.md §6). Job-backed call:
`Running → Done | Cancelled | still running at timeout`.

## 11. Mathematical semantics

Tool names are a bijection between identifiers and names (tool-generation.md §2.2, REQ-MCP-012).
Capability filtering is the subset relation: a tool is visible iff `required ⊆ granted` (security.md §2).
Promotion is defined by the ancestor relation on revisions: `target ⊑ source` (agent-sessions.md §7.2).
Audit ring semantics are a bounded FIFO with a monotone sequence (agent-sessions.md §6).

## 12. Invariants

INV-MCP-001 (no token material outside its hash) and INV-MCP-002 (one branch per open agent session, derived
actor) in agent-sessions.md §11. Generation invariants are REQ-MCP-012, REQ-MCP-013 and REQ-MCP-016.

## 13. Error behaviour

Protocol errors and tool execution errors per protocol.md §6.1; code table in agent-sessions.md §10,
hosting.md §5.1 and tool-generation.md §5; retryability per protocol.md §6.3. Errors are values; the host
never panics on a request (ARCH REQ-ARCH-040 applies to the decoder as well).

## 14. Edge cases

- A tool call whose session closes while it is in flight completes its envelope if the runtime already applied it; otherwise it is rejected with `err:agent.session_closed` (agent-sessions.md §3.2).
- A cancellation after applied: the command stays applied (protocol.md §8).
- A `dry_run` of a command that would fail: the error is returned, no preview (generic-tools.md §4 step 2).
- Two agents on the same document: separate branches, no conflict until promotion (agent-sessions.md §7.1).
- A browser disconnect mid-call: `browser_not_connected`, client re-reads the head (hosting.md R-4).
- Empty `batch` is rejected (length 1 to 256); empty `txn_execute` is allowed and changes nothing (length 0 to 4096, the ARCH limit of one flat transaction).
- A call with no agent session (other than `agent_open`) is refused with `err:agent.session_required` before any session lookup (tool-generation.md §5 step 3, ADR-0809).
- A retry after a lost response carries a document precondition; a retry without one is refused as stale rather than applied twice (agent-sessions.md §5.4).

## 15. Resource constraints

| Quantity | Value | Where |
|---|---|---|
| Inbound JSON-RPC message | 4 MiB | protocol.md §11 |
| Outbound serialized response | 8 MiB | protocol.md §11 |
| Tools or resources per page | 100 | protocol.md §4 |
| Calls in flight per session | 8 | protocol.md §11 |
| Subscriptions per session | 256 | protocol.md §11 |
| Agent sessions per host | 64 | agent-sessions.md §3.4 |
| Audit entries per session | 4096 | agent-sessions.md §6 |
| Batch items | 256 | generic-tools.md §3 |
| Transaction entries | 4096 | ARCH; `txn_execute` takes at most 4096 commands (no checkout entry, rulings R4.2) |
| Render PNG | 4 194 304 bytes | protocol.md AC-MCP-011.2 |
| Pairing frame | 4 MiB; file frame 64 MiB | hosting.md §4 |
| Idle session expiry | 4 hours | agent-sessions.md §3.3 |
| Pairing token lifetime | 15 minutes | hosting.md §4.2 |

## 16. Platform considerations

Generation and the MCP model are identical on native and wasm32. Transports and the pairing server are
native-only; the browser has the client bridge only (hosting.md §6–§7). Discovery files follow the
platform rules of PLAT. The HTTP endpoint binds loopback only on every platform.

## 17. Security considerations

Two-layer authority (security.md §1); grants and profiles (§2–§3); token handling (§4); filesystem
containment (§5); threat model T1–T10 (§6); audit (§7). Browser sandbox and process limits (§8 and
hosting.md §6).

## 18. Interaction behaviour

Agents interact only through tools, resources and subscriptions. The native app's MCP panel shows agent
sessions, the paired browser origin and token state (hosting.md §8). A human can see and read every agent
branch; promotion is the human-visible step where an agent's work joins `main`.

## 19. Testing requirements

tests.md lists TEST-MCP-001 to TEST-MCP-067 (with gaps at 002, 004, 006, 009, 044, 048, 056, which are not assigned) with their verification methods. Every requirement of this
area has at least one test; every test names the acceptance criteria or invariants it verifies.

## 20. Acceptance criteria

The acceptance criteria are the `AC-MCP-…` headings of the files above. The end-to-end acceptance for the
autonomous MCP scenario is SCN-05 (reference-scenarios/SCN-05-autonomous-mcp.md), the single acceptance source. worked-session.md maps each of its steps and failure rows to the MCP tool, requirements and tests (REQ-MCP-051).

## Requirement index

| Requirement | File |
|---|---|
| REQ-MCP-001, 003, 005, 007, 008, 010, 011, 037 | protocol.md |
| REQ-MCP-012, 013, 014, 015, 016 | tool-generation.md |
| REQ-MCP-017 to 022 | generic-tools.md |
| REQ-MCP-023, 024 | resources.md |
| REQ-MCP-025 to 028 | agent-sessions.md |
| REQ-MCP-029 to 032 | security.md |
| REQ-MCP-033, 034, 035, 036 | hosting.md |
| REQ-MCP-037 | protocol.md (limits checked before work) |
| REQ-MCP-038 | agent-sessions.md (sweep and expiry) |
| REQ-MCP-039 | hosting.md (bridge loss, discovery file) |
| REQ-MCP-040 | agent-sessions.md §5.4 (CommandId counter, submit lock, retry) |
| REQ-MCP-041 | generic-tools.md §7 (render cache and eviction) |
| REQ-MCP-042 | agent-sessions.md §3.1, security.md §1 (bootstrap actor, session-required) |
| REQ-MCP-043 | agent-sessions.md §7.2 (promotion target and recovery) |
| REQ-MCP-044 | agent-sessions.md §6 (fault between apply and audit entry) |
| REQ-MCP-047 | security.md §2.1 (capability rules M-1 to M-11) |
| REQ-MCP-048 | security.md §3.2 (destructive tools refused by default) |
| REQ-MCP-049 | security.md §4 (secret material never in an output channel) |
| REQ-MCP-051 | worked-session.md §5 (the worked session maps SCN-05 one to one) |
| REQ-MCP-050 | security.md §3.3 (unaccepted export needs a human grant from the native app) |

Coalescing (notification rules) is stated under REQ-MCP-010; size bounds under REQ-MCP-011; no requirement numbers 045 and 046 are assigned.
