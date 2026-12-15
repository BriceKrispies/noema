# Rust SDK

Owner: AUTO. Index: [index.md](index.md). Decisions: [ADR-0808](../decisions/ADR-0808.md) (one typed client over
the generated `Command` and `QueryRequest` types, in-process and remote), [ADR-0816](../decisions/ADR-0816.md) (authority of
the in-process client) and [ADR-0817](../decisions/ADR-0817.md) (a remote client is an agent session; the HTTP transport
waits for a pinned client). Crate `eidovra-sdk` (requested in
CI-MCP-07 and [_interfaces.md](_interfaces.md)). Binding: ARCH commands.md, queries.md, runtime.md;
MCP tool-generation.md and generic-tools.md (the JSON that remote calls send is the MCP argument JSON).

## 1. Purpose

Rust programs (integration tests, build pipelines, tools written against eidovra) drive the application with
the same types as the UI and the MCP server. The SDK adds no operation of its own: each method below is a
command, a query or a generic tool of the registry.

## 2. Crate

`eidovra-sdk` is a library crate. Its dependencies are `eidovra-base`, `eidovra-core` (types and `transition`/`query`
for the in-process client), `eidovra-runtime` (in-process only) and `eidovra-mcp` (the descriptors and the argument
JSON of the generated tools, remote only). The remote transports are a stdio child process (`eidovra-headless mcp --stdio`, which needs no HTTP crate) and
Streamable HTTP with the bearer token of MCP security.md §4. The Streamable HTTP transport needs one HTTP client crate
that PLAT pins in platforms/technology-baseline.md §2.2 and that ARCH allows in crate-graph §4 by ADR; the SDK names no HTTP
crate itself. It is built only after both rows exist (ADR-0817, DEF-PLAT-R4-600, DEF-ARCH-R4-601). Until then the stdio
transport is the only remote transport. The SDK depends on no server crate and on no `eidovra-mcp-host` (DEF-AUTO-R1-023). It depends on no GUI crate and on no GPU crate.

**Authority.** The in-process client (no host) runs as actor `sdk` with the Human base rights minus every `host.*`
capability (capabilities.md §3.2, rulings-r1 R7.4, ADR-0816); it reads no credential, because it runs inside the caller's
own process and project. A remote client is not an `SdkRun`: it is bound to one agent session (§6, rule R-0), its actor is
that session's ActorId, and its authority is the session's grants (agent-sessions.md §4). This supersedes ADR-0816 point 4
for the remote transports (ADR-0817). The SDK holds no profile: the profile mechanism of earlier drafts is withdrawn
(ADR-1017 item 5), and no SDK actor is granted a profile.

**Crate placement.** `eidovra-sdk` is the in-process automation client and its remote transport library (ADR-0816). The
binary `eidovra-headless` is the binary target of the boundary crate `eidovra-cli` (crate-graph §2.2); it is not a separate
crate, and the SDK does not depend on it (ADR-0816).

## 3. Client trait and result types

```rust
pub trait Client {
    /// Applies one command. `opts.mode` is Execute or DryRun.
    fn execute(&mut self, command: Command, opts: ExecOpts) -> Result<Outcome, SdkError>;
    /// Answers one query.
    fn query(&mut self, request: QueryRequest) -> Result<QueryResult, SdkError>;
    /// Applies commands in order: atomically (one flat transaction) or one by one.
    fn batch(&mut self, commands: Vec<Command>, atomic: bool) -> Result<BatchResult, SdkError>;
    /// Renders a PNG through the canonical renderer (generic tool render_preview).
    fn render(&mut self, request: RenderRequest, timeout: Duration) -> Result<RenderedPng, SdkError>;
    /// Promotes an experimental branch into the base branch (generic tool promote).
    fn promote(&mut self, request: PromoteRequest) -> Result<Outcome, SdkError>;
    /// Validates an asset, a document or a project (generic tool validate).
    fn validate(&mut self, request: ValidateRequest) -> Result<ValidationReport, SdkError>;
    /// Compares two revisions, one page at a time (generic tool compare_revisions).
    fn compare(&mut self, request: CompareRequest, cursor: Option<String>) -> Result<ComparePage, SdkError>;
    /// Runs a simulation (generic tool simulate): sandbox init and step.
    fn simulate(&mut self, request: SimulateRequest, timeout: Duration) -> Result<SimulateResult, SdkError>;
    /// Exports a document through an export profile (generic tool export).
    fn export(&mut self, request: ExportRequest, timeout: Duration) -> Result<ExportResult, SdkError>;
}

pub struct ExecOpts {
    pub mode: ExecutionMode,                  // ARCH
    pub precondition: Option<Precondition>,   // ARCH
}

pub struct Outcome {
    pub applied: bool,
    pub effects: Vec<EffectDescription>,      // ARCH
    pub result: CommandResult,                // the owner's Result type, boxed as CommandResult
    pub revision_after: Option<RevisionId>,   // PER
}

pub struct BatchResult {
    pub applied: Vec<Outcome>,                // outcomes applied, in order (empty if the atomic batch failed)
    pub failure: Option<BatchFailure>,        // absent when every command applied
}

pub struct BatchFailure {
    pub index: usize,                         // position of the failing command in the input
    pub error: CommandError,                  // ARCH
}

pub enum SdkError {
    Command(CommandError),                    // ARCH
    Query(QueryError),                        // ARCH
    Transport { reason: TransportReason },    // remote only
    Refused { code: ErrorCode },              // permission denied (SEC) or refused by the remote host
    Timeout { job: JobId },                   // render, simulate or export wait exceeded
}

pub enum TransportReason { Closed, Io, Protocol, Auth }
```

`CommandResult` is a type-erased wrapper: `Command` variants carry their `Result` type, and the SDK returns it through the
owner-generated `TryFrom<CommandResult>` implementations so that a caller gets the typed result
(`let id: LayerId = outcome.try_into()?`). `PromoteRequest`, `ValidateRequest`, `CompareRequest`, `ComparePage`,
`SimulateRequest`, `SimulateResult`, `ExportRequest` and `ExportResult` are the input and output types of the generic tools
of MCP generic-tools.md §6 and §8–§12, with the same fields and presence rules.

## 4. Typed helpers

The registry macros generate, per namespace, a builder with one method per verb, returning a `Command`:

```rust
let cmd = Command::Layer(LayerCommand::Create(LayerCreate { document, name: "body".into(), kind: LayerKind::Normal }));
let outcome = client.execute(cmd, ExecOpts::default())?;
```

Generation is the same macro output that the UI and MCP use (ARCH commands.md §1.2), so a helper cannot differ from the
`Command` enum. `ExecOpts::default()` is `Execute` with no precondition.

## 5. In-process client

```rust
pub struct InProcess {
    runtime: Runtime,                    // eidovra-runtime; owns the one AppState of this process
    actor: ActorId,                      // `sdk` for a project store; `sdk` also for an in-memory project
    replica: ReplicaId,                  // drawn at construction from OS entropy (ADR-0201)
    next_id: CommandId,                  // set at construction, see I-6
}
```

| Rule | Statement |
|---|---|
| I-1 | `execute` builds the envelope (`id = next_id`, `actor`, `replica`, `issued_at` from the process clock, `precondition`, `mode`), submits it to the runtime inbox and waits for its turn; it returns the runtime's result. |
| I-2 | `next_id` advances only on `Ok` (this rule is the SDK's own; ARCH rule E4 requires only that CommandIds increase across applied commands); a rejected envelope does not consume the id. |
| I-3 | `query` answers from the state of the current turn (runtime R5). |
| I-4 | An in-process dry run returns the runtime's preview and never runs an effect (runtime R4, the preview slot of runtime.md). |
| I-5 | The in-process client runs the effect runner as the runtime does; jobs run on the pool; `render`, `simulate` and `export` wait for their jobs. |
| I-6 | Over a project store the client starts `next_id` at one more than the highest `sdk` CommandId in the history, read under the write lock, as REQ-AUTO-013 requires for the CLI. Over an in-memory project it starts at 1. |

### 5.1 Test fixture

| Rule | Statement |
|---|---|
| T-1 | `InProcess::from_fixture(fixture: TestSession, runtime: Runtime)`, and the host start-up that takes a fixed token record in place of an OS-entropy draw, are compiled only under the cargo feature `test-fixtures` of `eidovra-sdk` and of the host crate. No release artefact, no CLI and no shipped SDK enables it. The production constructors take no fixture: `InProcess` is built with actor `sdk` as §5 states, and `Remote::open` and `Remote::connect` are unchanged (R-0). |
| T-2 | `TestSession` holds the 32-byte key of its `TokenRecord` (mcp/agent-sessions.md §2.2), a `ReplicaId` and the profile name `author`. Its values are test data and are never used outside a test. |
| T-3 | `from_fixture` runs `cmd:agent.open` as the bootstrap actor under rule G8b, in its own transition on its own runtime, with the fixture's values in place of the host-filled fields (mcp/agent-sessions.md §2.3). The grants are installed by that transition (mcp/security.md §3.1), so the in-process client holds the grants that a production open installs. |
| T-4 | The in-process client's actor is the agent actor derived from the token record (mcp/agent-sessions.md §2.1), with trust class `Agent`, not the `sdk` actor. Its authority therefore matches the remote session, including the rule that only `Host` and `Human` actors may accept `confirmed` (mcp/security.md M-14). |

## 6. Remote client

```rust
pub struct Remote {
    transport: Box<dyn JsonRpcTransport>,  // stdio child; Streamable HTTP only when ADR-0817 point 2 is met
    session: SessionToken,                 // the `ags_` text of agent-sessions.md §2.2, never printed or logged; required at construction
}
```

**§6.1 Construction.** `Remote::open(transport, OpenArgs { label, document, base_branch })` sends `tools/call` `agent_open`
on the transport. Its arguments are the three agent-facing fields of agent-sessions.md §9 (`label`, `document`, `base_branch`);
the host fills the rest. The `token` field of the tool result is stored as `session`. Over Streamable HTTP the discovery
token of security.md §4.1 is the bearer for this one call, and the session token replaces it for later calls. `Remote::connect(transport, session)`
is the reconnect form for Streamable HTTP. The stdio child is bound to its session by its own `agent_open` (agent-sessions.md §2.4),
so `Remote::open` over stdio needs no token argument.

| Rule | Statement |
|---|---|
| R-0 | `Remote` is constructed only through one of the two procedures of this section, each of which yields a session token. `Remote::open` (stdio child, or HTTP with the discovery token) sends `agent_open` with the labels and document of §6.1 over a session-less connection, then keeps the returned `token` (agent-sessions.md §2.2) as `session`; for stdio the connection is bound to that session by the host (agent-sessions.md §2.4). `Remote::connect` takes an existing `ags_` token for Streamable HTTP and is refused by the host if the session is closed (`err:agent.session_closed`). No other constructor exists. |
| R-1 | `execute` serializes the `Command` with the serde JSON of ARCH (commands.md §2), wraps it as the tool arguments of the generated tool (for example `layer_create`, tool-generation.md §3), adds `precondition`, `dry_run`, and calls `tools/call`. |
| R-2 | The result's `structuredContent` is decoded into `Outcome`; `isError` maps to `SdkError::Command` (with the `McpErrorPayload` converted to `CommandError`). `err:permission.denied` maps to `SdkError::Refused`. |
| R-3 | `query` uses the query's tool (`<ns>_<noun>`, tool-generation.md §2) and decodes the `result`. |
| R-4 | Transport failures map to `SdkError::Transport`. The call is not retried automatically. A state-changing call is resubmitted only with a document precondition, and only after the head is read with `qry:branch.list` (MCP agent-sessions.md §5.4, DEF-MCP-R1-012). |
| R-5 | `render`, `simulate` and `export` use their generic tools; `Timeout` is returned with the job id when the tool returns `status: "running"`. |
| R-6 | `batch` sends the commands as one `batch` or `txn_execute` call (atomic) or as a `batch` call with `stop_on_error = true`; the response maps to `BatchResult` by item index. |

## 7. Equivalence

The in-process and remote clients are required to agree. The two clients differ in authority by construction (the
in-process client is actor `sdk` with Human base rights; a remote client is an agent session with its profile's grants),
so the equivalence harness puts both on one authority. (1) The corpus contains only the commands and queries that the
`author` profile grants (security.md §3.2) and no destructive command, so no call is refused for authority on one side only.
(2) The harness builds both sides from one `TestSession` (§5.1, rules T-1 to T-4). The remote side is a host started with that
fixture, whose `agent_open` installs the fixture's token record and replica. The in-process side is `InProcess::from_fixture`. Both
hold the same ActorId (derived from the token record), the same ReplicaId and the same grants with trust class `Agent`, so an
applied outcome carries the same ids on both sides (contracts.md §6.2). With those
fixed, the same command on the same state gives the same `Outcome` and the same error codes. Queries and dry runs
agree without any fixing (DEF-AUTO-R1-006). Calls outside the corpus are tested separately: a remote call outside the
profile is refused, the in-process call is not compared with it.

### REQ-AUTO-007 — In-process and remote clients agree
- **Statement:** For every command, query and generic tool used in the conformance corpus, the in-process and remote clients return equal `Outcome`, `QueryResult`, `BatchResult`, and error values, and the states they leave are equal by `ContentHash`, under the fixed-id harness of §7 for applied outcomes. The remote client of the corpus is built by `Remote::open` (§6.1).
- **Priority:** must

#### AC-AUTO-007.1 — Client equivalence
- **Criterion:** For 2000 generated command and query calls drawn from the `author` profile's corpus of §7 (no destructive command) on identical starting projects, with both clients holding the same ActorId, ReplicaId and grants, the in-process and remote results are equal (canonical JSON), and the final `ContentHash` values are equal, with zero differences. Queries and dry runs are compared without fixed ids; applied commands are compared with the fixed-id harness. Zero differences.
- **Verification:** integration (TEST-AUTO-007)
- **Class:** exact

```test
kind := integration.
given := [generated(2000, author_profile_corpus_call_without_destructive_command), identical_starting_projects, same_actor_replica_and_grants(in_process_client, remote_client)].
do := [run_in_process(call), run_remote(call)].
expect := [canonical_json(in_process_result) == canonical_json(remote_result), content_hash(in_process_final_state) == content_hash(remote_final_state), fixed_id_harness_for_applied_commands == true, differences == 0].
```

#### AC-AUTO-007.2 — Generic methods agree
- **Criterion:** For each of `promote`, `validate`, `compare`, `simulate` and `export`, 100 generated calls on identical projects give equal results in the two clients, and each method's remote call names exactly one generic tool of MCP generic-tools.md. Zero differences over 500 calls.
- **Verification:** integration (TEST-AUTO-007)
- **Class:** exact

```test
kind := integration.
given := [generated(100, promote_call), generated(100, validate_call), generated(100, compare_call), generated(100, simulate_call), generated(100, export_call), identical_projects].
do := [run_in_process(call), run_remote(call)].
expect := [results_equal == true, generic_tools_named_by_remote_call(promote) == 1, generic_tools_named_by_remote_call(validate) == 1, generic_tools_named_by_remote_call(compare) == 1, generic_tools_named_by_remote_call(simulate) == 1, generic_tools_named_by_remote_call(export) == 1, differences == 0].
```

### REQ-AUTO-008 — Typed helpers are the generated command enum
- **Statement:** Every typed helper builds exactly the `Command` value that the registry defines for its identifier, and no helper exists without an identifier.
- **Priority:** must

#### AC-AUTO-008.1 — Helper coverage
- **Criterion:** For every `cmd:` identifier there is exactly one helper, and for each helper a round trip `helper → Command → JSON → Command` is the identity. Zero violations over the registry.
- **Verification:** round-trip (TEST-AUTO-008)
- **Class:** exact

```test
kind := round_trip.
given := [registry_cmd_identifiers].
forward := command_json(helper_command(identifier)).
backward := command_from_json(command_json(helper_command(identifier))).
expect := [backward == helper_command(identifier), exactly_one_helper_for_identifier == true, violations == 0].
```

### REQ-AUTO-015 — A batch reports the applied prefix and the failing index
- **Statement:** `batch` returns, in both modes, the outcomes that applied and, when a command failed, its index and error. An atomic batch that fails applies none of its commands and reports the failing index.
- **Priority:** must

#### AC-AUTO-015.1 — Prefix and failure index
- **Criterion:** For 300 generated batches of 1 to 200 commands with one failing command at index i, non-atomic: `applied` holds exactly the i outcomes before it and `failure.index == i`; atomic: `applied` is empty, the document hash is unchanged and `failure.index == i`. Zero violations.
- **Verification:** integration (TEST-AUTO-015)
- **Class:** exact

```test
kind := integration.
given := [generated(300, batch_of_1_to_200_commands_with_one_failing_command_at_index(failing_index))].
do := [run_batch(commands, atomic_false), run_batch(commands, atomic_true)].
expect := [applied_count_non_atomic == failing_index, failure_index_non_atomic == failing_index, applied_empty_atomic == true, document_hash_after_atomic == document_hash_before_atomic, failure_index_atomic == failing_index, violations == 0].
```

## 8. Errors and limits

- Errors are the ARCH and owner types, wrapped in the `SdkError` variants only.
- The SDK never panics on a reachable error; `unwrap` is denied by the crate's lints (ARCH).
- Remote response size and request size limits are the MCP limits (MCP protocol.md §11).

## 9. Threading and platform

- `InProcess` is `Send` only if the runtime is; the default runtime is single-threaded (ADR-0102), so the client is used from one thread at a time. The SDK provides no shared-state wrapper.
- The SDK is native-only in version 1. The browser uses the app's own runtime, not the SDK.

## 10. Testing

TEST-AUTO-007, TEST-AUTO-008 and TEST-AUTO-015 in [tests.md](tests.md).
