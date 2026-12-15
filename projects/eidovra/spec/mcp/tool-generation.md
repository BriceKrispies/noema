# Tool generation from the command and query registry

Owner: MCP. Index: [index.md](index.md). Decision: [ADR-0800](../decisions/ADR-0800.md) (names,
reserved keys and the generation rules). Binding: ADR-0010 (tools are generated from the registry),
commands.md §1–§2 (`Command` mapping and JSON shape), queries.md §1 (`QueryRequest` mapping),
identifiers.md §4 (`Surfaces`).

Every `cmd:` and `qry:` identifier of the registry becomes exactly one MCP tool. UI and MCP cannot
drift because the tool, its schema and its decoder are produced from the same payload definition that
the UI constructs (commands.md §10). Under ADR-0015 that definition is a Noema definition emitted as Rust, so the
generator reads the emitted registry and the Rust shapes named here are the shape of that emitted code. No MCP tool has a hand-written schema, except the generic tools
of [generic-tools.md](generic-tools.md), which are wrappers over generated tools.

## 1. Inputs to generation

The generator runs at build time in `eidovra-mcp` and reads, for each identifier, the following
registry data produced by the registry emitter of the Noema definitions (ADR-0015; commands.md §1.2):

| Field | Source | Used for |
|---|---|---|
| `id` | `cmd:<ns>.<verb>` or `qry:<ns>.<noun>` | tool name, mapping to the enum variant |
| `payload` | the payload type named in the enum variant | input schema (`schemars`) |
| `result` | the `Result` field of the identifier | output schema |
| `errors` | the `Errors` field | documentation text and the retryability table |
| `title`, `doc` | the definition heading and the rustdoc of the variant | `title`, `description` |
| `satisfies` | `Satisfies` field | traceability annotation in the descriptor (not sent to clients) |
| `surfaces` | `Surfaces` field | verification that an MCP surface is named |
| `capabilities` | SEC mapping (security.md §2) | filtering (agent-sessions.md §4) |
| `host_only` | SEC mapping (security.md §2) | visibility |
| `destructive` | registry flag set by the owner | `destructiveHint` |

Generation fails the build (not the run) when a command or query has no `Result`, no `Surfaces`
entry naming `MCP tool`, an empty rustdoc, or a payload type that does not derive `JsonSchema`.

## 2. Tool names

### 2.1 Rule

- A command `cmd:<ns>.<verb>` is the tool `<ns>_<verb>`.
- A query `qry:<ns>.<noun>` is the tool `<ns>_<noun>`.
- The separator between namespace and name is one underscore, and the namespace contains no underscore.

The contracts give the example `layer.create`. MCP 2025-11-25 allows dots in tool names, but the
dot is only a SHOULD-level character set rule and some model providers accept only letters, digits,
underscore and hyphen. Underscore is therefore the separator; `ui:menu.file.quit` already uses it
in ARCH `Surfaces` (`app_quit`, `txn_apply`, `job_cancel`). ADR-0800 records the decision.

### 2.2 Validity and bijection

Name regex for generated tools: `^[a-z][a-z0-9]*_[a-z][a-z0-9_]*$`, length at most 64 bytes.

Bijection argument: every namespace of the registry matches `[a-z][a-z0-9]*`. Rulings-r1 R7.1 and ADR-0800 state that
namespaces contain no underscore. The identifier syntax of identifiers.md §2.2 permits underscores in its segments, so
that rule is an extra constraint on namespaces, not a consequence of the syntax. It is enforced in two places: the
registry lint MCP-LINT-001 (this file) and `Namespace::new` of SEC (security/capabilities.md §2), which must refuse the
same names. MCP relies on this rule and not on the syntax of identifiers.md. The set of namespaces of contracts §9.1
contains no underscore. Under the rule the first underscore in a generated name is always the separator, so the
namespace and the remainder are recovered uniquely. Verbs may contain underscores
(`set_chain_length` in a namespace is a fine verb), because only the first underscore is the separator.

Collision rule: a `cmd:<ns>.<w>` and a `qry:<ns>.<w>` with the same namespace and word generate the same tool name.
Registry lint MCP-LINT-007 rejects such a registry at build time. The owner renames one of the two identifiers; MCP
does not add a kind suffix, so every tool name stays a pure function of the identifier text (REQ-MCP-012).

| Identifier | Tool name |
|---|---|
| command `layer.create` (illustrative namespace) | `layer_create` |
| `cmd:app.quit` | `app_quit` |
| `cmd:txn.apply` | `txn_apply` (the raw command; the generic `txn_execute` is in generic-tools.md §2) |
| `qry:job.get` | `job_get` |
| `qry:validate.asset` | `validate_asset` |
| `cmd:effect.result` | not exposed (host-only; §8) |

### 2.3 Reserved generic names

The generic tools of generic-tools.md (`txn_execute`, `batch`, `dry_run`, `query`, `subscribe`,
`promote`, `render_preview`, `compare_revisions`, `simulate`, `validate`, `export`) use fixed names.
None of them is a generated name, because generated names always contain the separator. `validate`
and `export` are generic names; the generated `validate_asset` and `export_*` commands do not collide. A generated name
equal to a generic name is a registry lint error (MCP-LINT-004, §10). The one such clash found in round 7 was the
REN command whose generated name was `render_preview`; REN renamed it to `cmd:render.request_preview`, whose generated name
is `render_request_preview` (rendering/commands.md), so the registry now passes MCP-LINT-004 (AC-MCP-012.4).

### REQ-MCP-012 — Tool names are a stable bijection with identifiers
- **Statement:** Every generated tool name is derived from exactly one `cmd:` or `qry:` identifier by §2.1, names are unique across generated and generic tools, and the mapping is invertible.
- **Priority:** must

#### AC-MCP-012.1 — Names unique and invertible
- **Criterion:** For the full registry at build time, the generated names are pairwise distinct, match the regex of §2.2 and length 64 or less, the inverse map recovers the identifier of every name, and no `cmd:`/`qry:` pair collides (MCP-LINT-007). Zero violations.
- **Verification:** static-analysis (TEST-MCP-012)
- **Class:** exact

```formal
statement := all(I, mcp.registry_identifier,
        holds(mcp.matches_name_regex(mcp.generated_name(I)) and str.byte_len(mcp.generated_name(I)) =< 64 and mcp.identifier_of_name(mcp.generated_name(I)) == I)
    & all(J, mcp.registry_identifier,
        holds(I \== J) => holds(mcp.generated_name(I) \== mcp.generated_name(J)))).
evidence := static("the full registry at build time").
```

#### AC-MCP-012.2 — Namespace lint
- **Criterion:** The registry lint MCP-LINT-001 accepts every namespace of contracts §9.1 and rejects the fixture namespaces `layer_x`, `_x` and `a_b_c`. `Namespace::new` (SEC) refuses the same three fixtures with `err:permission.invalid_name` and accepts every namespace of contracts §9.1. Zero misclassifications over the 73 namespaces and the 3 fixtures, in both checks.
- **Verification:** unit (TEST-MCP-047)
- **Class:** exact

```formal
statement := all(N, mcp.contracts_namespace,
        holds(array.all(mcp.lint(mcp.registry_with_namespace(N)), X => X \== "MCP-LINT-001") and mcp.namespace_new(N) == Ok()))
    & holds(array.any(mcp.lint(mcp.registry_with_namespace("layer_x")), X => X == "MCP-LINT-001")
        and array.any(mcp.lint(mcp.registry_with_namespace("_x")), X => X == "MCP-LINT-001")
        and array.any(mcp.lint(mcp.registry_with_namespace("a_b_c")), X => X == "MCP-LINT-001")
        and mcp.namespace_new("layer_x") == Err("permission.invalid_name")
        and mcp.namespace_new("_x") == Err("permission.invalid_name")
        and mcp.namespace_new("a_b_c") == Err("permission.invalid_name")).
evidence := [exhaustive, concrete].
```

#### AC-MCP-012.4 — A generated name equal to a generic name fails the build
- **Criterion:** A registry fixture holding a command in the namespace `render` with the verb `preview` (whose generated name is `render_preview`, equal to the generic tool of generic-tools.md §7) fails the build with MCP-LINT-004; the fixture holding `cmd:render.request_preview` passes. A second pair of fixtures does the same for each of the other ten generic names (a `cmd:` whose generated name equals it fails, a different word passes). Exact over 22 fixtures, and the production registry passes with zero MCP-LINT-004 findings.
- **Verification:** unit (TEST-MCP-047)
- **Class:** exact

```formal
statement := all(G, mcp.generic_tool_name,
        holds(array.any(mcp.lint(mcp.fixture("command_named_as", G)), X => X == "MCP-LINT-004")
            and array.len(mcp.lint(mcp.fixture("command_with_different_word", G))) == 0))
    & holds(array.count(mcp.lint(mcp.production_registry()), X => X == "MCP-LINT-004") == 0).
evidence := [exhaustive, concrete].
```

#### AC-MCP-012.3 — Collision lint
- **Criterion:** A registry fixture in which one namespace has a command and a query with the same word fails the build with MCP-LINT-007; the fixture in which the query has a different word passes. Exact over 2 fixtures.
- **Verification:** unit (TEST-MCP-047)
- **Class:** exact

```formal
statement := holds(array.any(mcp.lint(mcp.fixture("command_and_query_same_word")), X => X == "MCP-LINT-007")
    and array.len(mcp.lint(mcp.fixture("query_different_word"))) == 0).
evidence := concrete.
```

## 3. Input schema

### 3.1 Construction

For each identifier with payload type `P`, the input schema is `schemars::schema_for!(P)` in draft 2020-12 with these changes, in order:

1. Fields marked `#[mcp(host_filled)]` are removed from `properties` and `required` (§3.3).
2. The reserved keys of §3.2 are added to `properties`.
3. No session argument is added to `properties` or `required`. The agent session is carried by the `Authorization` header or by the stdio connection binding (agent-sessions.md §2.2, §2.4), never by a tool argument.
4. `additionalProperties` is `false` at the top level, mirroring `deny_unknown_fields` (commands.md J3).
5. `description` of each property is the rustdoc of the payload field.

A payload with no fields yields `{"type":"object","additionalProperties":false,...}`, the form the
2025-11-25 tools rule recommends for parameterless tools.

### 3.2 Reserved keys

| Key | Schema | Tools | Meaning |
|---|---|---|---|
| `confirmed` | boolean, default false | command tools | Requests a confirmation that Host and Human actors can give, and that an agent session can give only when it holds `destructive.confirm` from the `trusted` profile (grants.md G10, ADR-1168). Any other agent session that sends `confirmed = true` is refused with `err:permission.denied` and no details at decode step 4 (security.md M-14). Reserved keys are removed before §5 step 5. |
| `precondition` | `{"project_hash": hex64}` or `{"document": id, "revision": id}` | commands | `Precondition` of commands.md §3 |
| `dry_run` | boolean, default false | commands | `ExecutionMode::DryRun` when true |

A payload field whose name equals a reserved key is a registry lint error (MCP-LINT-002). Reserved
keys are not part of the payload, so they never reach `Command` decoding; the MCP decoder removes them
before §5 step 4.

`precondition` is a tool-level object, not a payload field: its two forms are the two `Precondition`
variants (commands.md §3) with `project_hash` written as lowercase hexadecimal of the 32-byte
`ContentHash`. A document id in `precondition.document` uses the id text form of identifiers in
data-model/identity.md.

### 3.3 Host-filled fields

Some payload fields carry values the core must receive but an agent must not choose: the session
token hash, the replica id of a new agent session, the branch name of an experimental branch. Such
fields are annotated `#[mcp(host_filled)]` in the owner's payload type. The generator removes them
from the schema. The host fills them before the envelope is built (agent-sessions.md §2.3). If a
client supplies a host-filled field, the decoder rejects it with `err:agent.invalid_arguments`
(details `field`), because `deny_unknown_fields` sees it as unknown.

### REQ-MCP-013 — Generated input schema equals the payload type
- **Statement:** The input schema of every generated tool accepts exactly the JSON objects that the payload type's serde decoder accepts, plus the reserved keys of §3.2 and no host-filled field.
- **Priority:** must

#### AC-MCP-013.1 — Schema and decoder agree
- **Criterion:** For each generated tool and 1000 random JSON values, schema validation accepts the value if and only if the decoder (with reserved keys removed) accepts it. Zero disagreements.
- **Verification:** round-trip (TEST-MCP-013)
- **Class:** exact

```test
kind := round_trip.
given := [every_generated_tool, random_json_values(1000)].
forward := schema_validates(input_schema(tool), json_value).
backward := decoder_accepts_with_reserved_keys_removed(tool, json_value).
samples := 1000.
expect := [forward == backward, disagreements == 0].
```

#### AC-MCP-013.2 — Host-filled fields are absent from schemas
- **Criterion:** No `inputSchema` of any tool contains a property marked host-filled; a call supplying one returns `err:agent.invalid_arguments`. Zero exceptions over all tools.
- **Verification:** round-trip (TEST-MCP-013)
- **Class:** exact

```test
kind := round_trip.
given := [every_generated_tool, host_filled_field_supplied_per_tool].
forward := host_filled_properties_in_input_schema(tool) == 0.
backward := call_with_host_filled_field(tool) == Err("agent.invalid_arguments").
expect := [forward == true, backward == true].
```

## 4. Output schema and result

### 4.1 Command tools

`outputSchema` of a command tool is the schema of `type:CommandOutcome` with `result` set to the
schema of the command's `Result` type (`{"type":"null"}` when the result is `()`):

### type:CommandOutcome

- **Owner:** MCP

```rust
#[derive(Serialize, Deserialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct CommandOutcome {
    pub applied: bool,                    // true when Execute submitted an envelope and the runtime applied it; false for DryRun and for a zero-command list (no envelope)
    pub mode: ExecutionModeText,          // "execute" | "dry_run"
    pub command: String,                  // cmd: id text without prefix, e.g. "layer.create"
    pub branch: Option<String>,           // branch the command ran on (agent sessions always set it)
    pub revision_before: Option<String>,  // head revision of the branch before, Id-text form; null when no project change
    pub revision_after: Option<String>,   // head after an Execute that changed the project; for DryRun the predicted id is not given, so null
    pub effects: Vec<EffectDescription>,  // ARCH describe_effects (effects-jobs.md §1.2); EffectDescription itself is ARCH's
    pub result: serde_json::Value,        // the command Result, validated against the result schema
}

```

`ExecutionModeText` serializes as the strings `"execute"` and `"dry_run"`; it is MCP's view of
`ExecutionMode` (ARCH), not a second definition of it. `EffectDescription` is ARCH's type
(effects-jobs.md §1.2), referenced by name. A DryRun reports `applied: false` and has
`revision_after: null` because a dry run mints no revision.

### 4.2 Query tools

The output schema of a query tool is `{"type":"object","required":["result"],"properties":{"result": <QueryResult schema for this variant>},"additionalProperties":false}`.
The query result types are the owners' types (queries.md §1). `qry:app.status` is `AppStatus`
(queries.md §2).

### REQ-MCP-014 — Results carry the outcome envelope
- **Statement:** Every successful command call returns a `CommandOutcome`; every successful query call returns the query's result inside `{ "result": ... }`. A DryRun returns the same `effects` list that the Execute would produce (ARCH transition.md §5, AC-ARCH-044.1) and changes no state.
- **Priority:** must

#### AC-MCP-014.1 — Dry run returns Execute's effect list
- **Criterion:** For 1000 generated command calls, the `effects` of the DryRun result equal the `effects` of the Execute result on the same state (compared by `describe_effects` text), and the document `ContentHash` is unchanged after the DryRun. Zero violations.
- **Verification:** integration (TEST-MCP-014)
- **Class:** exact

```test
kind := integration.
given := [generated_command_calls(1000)].
do := [dry_run_then_execute_on_same_state_each_call()].
expect := [describe_effects(dry_run_result) == describe_effects(execute_result), document_hash_unchanged_after_dry_run == true].
```

## 5. Argument decoding pipeline

A `tools/call` is decoded in this order; the first failure is returned and nothing is applied.

| Step | Action | Failure |
|---|---|---|
| 1 | Check `name` is a known generated or generic tool; if the connection has no session and the tool is not `agent_open`, go to step 3 | `-32602` unknown tool. A tool the session does not hold is also `-32602` (it is absent from the list, security.md §2) |
| 2 | Check `arguments` is a JSON object (absent means `{}`) | `err:agent.invalid_arguments`, `field = ""` |
| 3 | Check the session carriage is present: an `Authorization` header token or a bound stdio session (agent-sessions.md §2.4). `agent_open` is the one tool that needs none, and it must not be presented with a session | `err:agent.session_required` (absent, on any tool but `agent_open`; on a stdio connection whose binding was removed, on every tool including `agent_open`, agent-sessions.md §2.4); `err:agent.invalid_arguments`, `field = "authorization"` (present on `agent_open`) |
| 4 | Validate reserved keys (`precondition` shape, `dry_run` type, `confirmed` type). For an agent session without `destructive.confirm` from `trusted`, `confirmed = true` is refused here (security.md M-14, grants.md G10). A session token in the arguments is not a reserved key: it is an unknown field, refused at step 6 (host-hardening.md T7) | `err:agent.invalid_arguments`, `field` = key; `err:permission.denied` (no details) for `confirmed = true` |
| 5 | Remove reserved keys; validate the rest against the payload schema (§3) | `err:agent.invalid_arguments`, `details.pointer` = JSON pointer of the first failing schema error (protocol.md §6.1) |
| 6 | Decode the payload with serde (`deny_unknown_fields`, no defaults; commands.md J3–J4). Host-filled fields present in the arguments are unknown fields here | `err:agent.invalid_arguments` with `details.pointer` (the serde error path, as a JSON pointer) |
| 7 | Resolve the agent session from the carriage of step 3 (agent-sessions.md §2.2, §2.4) | `err:agent.unknown_session`, `err:agent.session_closed` (details `reason`; expiry is a close with reason `IdleTimeout`) |
| 8 | Check the tool's capabilities for the session (security.md §2, §6.1); for a tool with `destructive` true, check `mcp.allow_destructive` (security.md §3.2). The capability check is the core's `authorize` inside `transition` for commands and inside `query` for queries (rulings R2.2, R2.3); the host's `tools/list` filter uses the same grant set. The destructive preference is a host check made before any envelope is built | SEC `err:permission.denied` with no details; `reason = "destructive_not_allowed"` where applicable (security.md §3.2). For `agent_open` there is no session, so no session filter applies: the host checks nothing at this step, and the core's `authorize` checks `write.agent` under rule G8b for the bootstrap actor (security.md §2.2, M-5) |
| 9 | Allocate the CommandId, build `CommandEnvelope` (§6) and call `transition` through the runtime, in the submit order of agent-sessions.md §5.4 | core error, unchanged |

Steps 7 and 8 are the only places where the session is consulted for authority; a call that fails step 3 never
reaches the session table.

Step 4 does not repeat the serde check of step 5 for types the schema cannot express; the schema is
a strict subset check, and serde is the authority. The two must agree (AC-MCP-013.1).

## 6. Envelope construction

For a command tool the host builds the envelope as follows:

| Field | Value |
|---|---|
| `id` | the next CommandId of the session's ActorId, from the host counter `next_id` allocated under the session submit lock (agent-sessions.md §5.4, REQ-MCP-040). The host does not read `last_command_per_actor` to choose it |
| `actor` | the session's `ActorId` (agent-sessions.md §2.1); the bootstrap actor for `agent_open`; `user` for the human host session |
| `replica` | the session's `ReplicaId` (boundary-allocated, ADR-0201); the new session's replica for `agent_open` (the bootstrap actor has no replica of its own, agent-sessions.md §2.1) |
| `issued_at` | host clock now (metadata only, contracts §8) |
| `precondition` | from the reserved key, or `None` |
| `mode` | `DryRun` when `dry_run` is true, else `Execute` |
| `command` | `Command::<Ns>(...)`, as the envelope's only command. No checkout or wrapper is added (agent-sessions.md §5.1) |

The envelope's actor selects the session's branch binding for the document (rulings R4.2), so a document-targeting
command needs no wrapper and the envelope never nests a transaction (ADR-0101). A command that is itself `cmd:txn.apply`
(the generated `txn_apply`) is sent with its own flat list. Error paths are the payload's own paths: for a flat list of
`txn_execute` the command at list position `i` reports `[Index(i)]`, and no index offset or `details.wrapped_index`
exists.

## 7. Annotations and descriptions

| Annotation | Rule |
|---|---|
| `readOnlyHint` | true for every query tool; false for command tools |
| `destructiveHint` | the registry `destructive` flag (owners set it for commands whose undo is `None` and that remove data: `asset.delete`, `project.close` with discard, `branch.delete`) |
| `idempotentHint` | false for every command tool; true for query tools |
| `openWorldHint` | false for every tool (the core has no network access, contracts §2 rule 5); true only for `export` tools whose target is outside the project directory |

`description` is the rustdoc of the payload variant, with `Satisfies` appended as the sentence
`Requirements: REQ-…`. The description of `txn_apply` also ends with the fixed sentence: "A transaction of more than 100 sub-commands (`UI_INLINE_TXN_COMMANDS_MAX`) is routed to the headless host or to a job and is never applied in the native frame loop." (the same sentence ends the
description of the generic `txn_execute`, generic-tools.md §2). `title` is the definition heading text after the identifier. Descriptions are
English and contain no file system path (commands.md E2).

### REQ-MCP-015 — Annotations and descriptions are complete
- **Statement:** Every generated tool has a non-empty `title`, a non-empty `description`, and the four annotations of §7 set according to its kind.
- **Priority:** must

#### AC-MCP-015.1 — Complete descriptors
- **Criterion:** For every generated tool, `title` and `description` are non-empty and at most 200 and 2000 bytes respectively, and `readOnlyHint` equals the query flag of §7. Zero violations.
- **Verification:** static-analysis (TEST-MCP-015)
- **Class:** exact

```formal
statement := all(T, mcp.generated_tool,
        holds(str.byte_len(title(T)) >= 1 and str.byte_len(title(T)) =< 200 and str.byte_len(description(T)) >= 1 and str.byte_len(description(T)) =< 2000 and read_only_hint(T) == mcp.is_query(T))).
evidence := static("the descriptor rules of section 7").
```

#### AC-MCP-015.2 — The transaction tool states its routing
- **Criterion:** The `description` of the generated tool `txn_apply` and of the generic tool `txn_execute` each contain, as their last sentence, the text of §7 stating that a transaction of more than 100 sub-commands is routed to the headless host or to a job and never applied in the native frame loop. Exact over the 2 descriptors.
- **Verification:** static-analysis (TEST-MCP-015)
- **Class:** exact

```formal
statement := holds(mcp.last_sentence(description(txn_apply_descriptor)) == "A transaction of more than 100 sub-commands (`UI_INLINE_TXN_COMMANDS_MAX`) is routed to the headless host or to a job and is never applied in the native frame loop."
    and mcp.last_sentence(description(txn_execute_descriptor)) == "A transaction of more than 100 sub-commands (`UI_INLINE_TXN_COMMANDS_MAX`) is routed to the headless host or to a job and is never applied in the native frame loop.").
evidence := concrete.
```

## 8. Host-only commands

Some commands are reachable only from the host process: `app.tick`, `app.timer_set`, `app.timer_clear`,
`effect.result`, `job.cancel` when issued by the host for a cancelled call, and the `diag.record` used by the host. The
autosave commands `autosave.probe` (tool `autosave_probe`) and `autosave.run` (tool `autosave_run`) are host-only too:
PER §8 accepts them from Host trust only, and their capability is `host.clock` (security.md M-16). The browser pairing commands `agent.pair_browser` and `agent.unpair_browser`, and the host-answered `qry:agent.bridge`, are
host-only too (hosting.md §8). The embedding pairing commands `embed.attach` and `embed.detach` are host-only in the same way (platforms/embedding.md §11.3, ADR-1169), and so are `script.open_folder` and `extension.open_folder`, which reveal the host's file system (capability `host.user`, ADR-1244). The other `script` and `extension` commands are ordinary generated tools (decision of 2026-12-12, `editor/pixel-editor/parity-gaps/scripting.md` §1.5): an agent session sees them only when a user has granted it `write.script` or `write.extension`, and the tool list is filtered by grants (§3).
Their SEC capabilities are `host.clock` (`app.tick`, `app.timer_set`, `app.timer_clear`, `autosave.probe`, `autosave.run`), `host.effects` (`effect.result`) and
`write.diag` (`diag.record`, excluded from every profile). The browser pairing commands and `qry:agent.bridge` need `host.user`
(security.md M-12), which only the `user` actor holds (capabilities.md §3.2). Host-only therefore means reachable through no agent
session and through no CLI or SDK actor, since neither holds a `host.*` capability. Audit appends are not commands (agent-sessions.md §6.1). Host-only tools are generated
with `host_only = true` and omitted from `tools/list` for every agent session. Calling them by name yields `-32602`,
the same as an unknown tool, so an agent cannot discover them.

## 9. Determinism and versioning

The descriptor list is serialized in name order with the canonical JSON writer of the serialization
spec (DATA), so its byte content is a pure function of the registry. A change in any descriptor is a
change in the `tools/list` content and fires `notifications/tools/list_changed` for sessions that
hold the changed tool's capability (protocol.md §9). The registry build identifier is the
`eidovra-mcp` crate version plus the `BLAKE3` digest of the serialized descriptor list, reported in
the `serverInfo.version` field of `initialize`; it is not part of any tool name.

## 10. Registry lints

| Lint | Rule |
|---|---|
| MCP-LINT-001 | Namespaces match `[a-z][a-z0-9]*` |
| MCP-LINT-002 | No payload field is named like a reserved key (§3.2) |
| MCP-LINT-003 | Every `cmd:` and `qry:` has a `Surfaces` entry naming `MCP tool` |
| MCP-LINT-004 | Generated names are unique, match §2.2 and differ from every generic name of §2.3 |
| MCP-LINT-005 | Every host-only command has a capability of §8 and no agent-visible capability |
| MCP-LINT-006 | Every payload type derives `JsonSchema` and `deny_unknown_fields` |
| MCP-LINT-007 | No `cmd:<ns>.<w>` and `qry:<ns>.<w>` pair generates the same tool name (§2.2) |
| MCP-LINT-008 | Every `cmd:` and `qry:` identifier has a non-empty capability rule result (security.md §2.1, REQ-MCP-047) |
| MCP-LINT-009 | The namespace `agent` is defined only by MCP (contracts §9.1); a command or query of `agent` in another owner's directory fails the build |

Lints run in `eidovra-archlint` as additional checks, which ARCH owns; MCP states the rules and
requests the check registration in [_interfaces.md](_interfaces.md).

## 11. Platform, security, performance

- Platform: generation is pure and produces the same descriptors on native and wasm32.
- Security: the schema never describes a host-only or capability-denied field, so an agent cannot learn of capabilities it does not hold from `tools/list`; the list is filtered (protocol.md §4, agent-sessions.md §4).
- Performance: the descriptor list for the full registry is built once per build and cached in the host; `tools/list` pages are slices of that cache (no per-request schema generation).

## 12. Requirements (generation)

| Requirement | Subject |
|---|---|
| REQ-MCP-012 | names |
| REQ-MCP-013 | input schema and decoder |
| REQ-MCP-014 | outcome envelope |
| REQ-MCP-015 | descriptors |
| REQ-MCP-016 | every command and query has a tool (below) |

### REQ-MCP-016 — Every command and query is a tool
- **Statement:** The set of generated tools equals the set of `cmd:` and `qry:` identifiers of the registry, minus the host-only commands of §8, which are generated but hidden.
- **Priority:** must

#### AC-MCP-016.1 — Set equality
- **Criterion:** The generated tool set equals `{cmd ids} ∪ {qry ids}` minus nothing, with host-only tools present in the host's internal table and absent from every agent's `tools/list`. Zero differences in a comparison over the registry at build time.
- **Verification:** static-analysis (TEST-MCP-016)
- **Class:** exact

```formal
statement := all(I, mcp.registry_identifier,
        holds(mcp.is_cmd_or_qry(I) == mcp.has_generated_tool(I))
    & (holds(mcp.host_only(I)) => holds(mcp.in_host_table(I) and (\+ mcp.in_agent_tools_list(I)))))
    & all(T, mcp.generated_tool,
        holds(mcp.is_cmd_or_qry(mcp.identifier_of_tool(T)))).
evidence := [static("the registry at build time"), static("the registry at build time")].
```

## 13. Descriptor types

### type:McpToolDescriptor

- **Owner:** MCP

```rust
pub struct McpToolDescriptor {
    pub name: ToolName,                      // §2
    pub title: String,                       // definition heading text after the identifier
    pub description: String,                 // rustdoc plus "Requirements: REQ-…"
    pub input_schema: serde_json::Value,     // §3
    pub output_schema: serde_json::Value,    // §4; for queries the query result schema
    pub annotations: ToolAnnotations,        // §7
    pub target: ToolTarget,
    pub required: Vec<Capability>,           // SEC; security.md §2
    pub host_only: bool,                     // §8
}
```

### type:ToolName

- **Owner:** MCP

```rust
pub struct ToolName(SmolStr);   // validated: generated names match §2.2; generic names are the fixed set of §2.3
```

### type:ToolTarget

- **Owner:** MCP

```rust
pub enum ToolTarget {
    Command(SmolStr),      // the full `cmd:<ns>.<verb>` text of the registry entry; the build checks it against the command identifiers of the owners (contracts §9.1)
    Query(SmolStr),        // the full `qry:<ns>.<noun>` text of the registry entry, checked the same way
    Generic(GenericTool),  // MCP, fixed set of generic-tools.md
}

pub enum GenericTool {
    TxnExecute, Batch, DryRun, Query, Subscribe, Promote, RenderPreview,
    CompareRevisions, Simulate, Validate, Export,
}
```

### type:ToolAnnotations

- **Owner:** MCP

```rust
pub struct ToolAnnotations {
    pub read_only_hint: bool,
    pub destructive_hint: bool,
    pub idempotent_hint: bool,
    pub open_world_hint: bool,
}
```

### type:ExecutionModeText

- **Owner:** MCP

```rust
pub enum ExecutionModeText { Execute, DryRun }   // JSON: "execute" | "dry_run"; MCP's view of ARCH ExecutionMode
```
