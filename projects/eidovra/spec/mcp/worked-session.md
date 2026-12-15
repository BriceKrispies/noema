# Worked agent session: the MCP side of the autonomous workflow scenario

Owner: MCP. Index: [index.md](index.md). Scenario: source brief section 21, "Autonomous MCP workflow". The single acceptance
source is [reference-scenarios/SCN-05-autonomous-mcp.md](../reference-scenarios/SCN-05-autonomous-mcp.md) with its parts
[2](../reference-scenarios/SCN-05-autonomous-mcp-2.md) and [3](../reference-scenarios/SCN-05-autonomous-mcp-3.md), which SCN
owns. This file holds no scenario value of its own: no identifier, no argument value, no expected result and no golden. It
states, for each step and failure row of SCN-05, which MCP tool carries the step, what MCP rule decides the wire behaviour,
and which MCP test checks it. Where this file and SCN-05 differ, SCN-05 governs, and the difference is a deficiency against
the file that is wrong. The earlier illustrative sketch of this file, with its replaced names, is withdrawn: every name below
is a defined identifier of the owning area, and SCN-05 names the arguments.

## 1. Wire shapes used by every step

The shapes follow protocol.md, tool-generation.md §4, generic-tools.md and resources.md. Angle brackets stand for the value
that the SCN-05 step names.

Request (every tool call; the agent session is never an argument, agent-sessions.md §2.2):

```json
{"jsonrpc": "2.0", "id": "<n>", "method": "tools/call", "params": {"name": "<tool>", "arguments": {"<field>": "<value of the SCN-05 step>"}}}
```

Success of a command tool (`structuredContent`, `type:CommandOutcome`):

```json
{"applied": true, "mode": "execute", "command": "<ns>.<verb>", "branch": "<session branch>", "revision_before": "<rev>", "revision_after": "<rev or null>", "effects": [], "result": {}}
```

Failure (`isError` true, `type:McpErrorPayload`):

```json
{"code": "<ns>.<code>", "message": "<text>", "path": [], "details": {}, "command": "<ns>.<verb>", "retryable": false}
```

`render_preview` returns `RenderPreviewResult` in `structuredContent` and the PNG as image content (generic-tools.md §7,
protocol.md REQ-MCP-011). `agent_open` adds `token` to the tool result outside `AgentOpenResult` (agent-sessions.md §2.2).

## 2. Step map

Each row is one row of the "Step-to-MCP index" of [SCN-05](../reference-scenarios/SCN-05-autonomous-mcp.md), cited by its step
number, in the order of the index: one row for each of the steps 1 to 22 and 6a. "Calls" repeats the tool calls of the index
for that step, with the same tool names. "Wire result" is what the MCP layer returns or records for the step, and "Audited" is
the number of audit entries the index gives for it (REQ-MCP-025). The MCP rules are the requirements whose acceptance criteria
decide the wire behaviour of the step, and the test column names the TEST-MCP entries that cover it. Steps whose calls compose
owner commands (SYN, PER, RIG, ART, EXP and the others) are covered for their command behaviour by the owner's tests, and here
only for the MCP path (decoding, capability filter, audit entry, branch binding).

| SCN-05 step | Calls (Step-to-MCP index) | Wire result | Audited | MCP rules | MCP test |
|---|---|---|---|---|---|
| 1 | `tools/list`; `txn_execute` without a token | Only `agent_open` is listed; the call is refused with `err:agent.session_required` | 0 | REQ-MCP-042 | TEST-MCP-042 |
| 2 | `agent_open` | One command `cmd:agent.open` under the `bootstrap` actor; the result holds `AgentOpenResult` and the host adds `token`; the branch is created inside the command (§4) | 0 | REQ-MCP-042, REQ-MCP-040, agent-sessions.md §3.1 and §8 | TEST-MCP-042, TEST-MCP-049 |
| 3 | `tools/list` (no tool call) | The list equals the grant closure of the session | 0 | REQ-MCP-029 | TEST-MCP-029 |
| 4 | `generator_instance_create` | `CommandOutcome` with `applied` true | 1 | REQ-MCP-013, REQ-MCP-047, REQ-MCP-025 | TEST-MCP-013, TEST-MCP-059, TEST-MCP-025 |
| 5 | `variation_create` | `CommandOutcome` with `applied` true | 1 | REQ-MCP-013, REQ-MCP-025 | TEST-MCP-013, TEST-MCP-025 |
| 6 | `variation_materialize` | `CommandOutcome` with `applied` true | 1 | REQ-MCP-013, REQ-MCP-025 | TEST-MCP-013, TEST-MCP-025 |
| 6a | `batch` (three `asset_create` items, then three `generator_instance_mount` items; one request) | One result per item in order; `stop_on_error` stops at the first failure | 1 | REQ-MCP-018 | TEST-MCP-018 |
| 7 | `query` (three `generator.status`, one `asset.get`); `resources/read` of `eidovra://job/{job}` only while a status is pending, not audited | One state value for all results of the request | 1 | REQ-MCP-018, REQ-MCP-024 | TEST-MCP-018, TEST-MCP-024 |
| 8 | `validate`, once per asset (three calls) | A query: no revision and no state change | 3 | REQ-MCP-024 | TEST-MCP-024 |
| 9 | `batch` (three `image_create_derived_layer` items, then three `render_binding_create` items; one request) | One result per item in order | 1 | REQ-MCP-018 | TEST-MCP-018 |
| 10 | `render_preview`, once per binding (three calls, frame 0) | `RenderPreviewResult` in `structuredContent` and the PNG as image content; the first call has `cached` false | 3 | REQ-MCP-011, REQ-MCP-041, generic-tools.md §7 | TEST-MCP-011, TEST-MCP-040, TEST-MCP-046 |
| 11 | `resources/read` of the render of step 10 (not audited); `query` of `render.cache_status` | The read never renders (it returns the stored PNG); the query reports the cache | 1 | REQ-MCP-041, resources.md §1.2 | TEST-MCP-040, TEST-MCP-024 |
| 12 | `query`, once per member (four queries each; three calls) | One state value per request | 3 | REQ-MCP-024 | TEST-MCP-024 |
| 13 | `query`, once per member and round (round 1 and round 2; four calls for two members) | One state value per request; round 2 reads the same state as round 1 unless a command intervened | 4 | REQ-MCP-018, REQ-MCP-024 | TEST-MCP-018, TEST-MCP-024 |
| 14 | `dry_run` (`artdir.set_pattern_tune`) | `mode` is `dry_run`, the revision is unchanged, and the preview is validated | 1 | REQ-MCP-019, REQ-MCP-014 | TEST-MCP-019, TEST-MCP-014 |
| 15 | `txn_execute` (`artdir.set_pattern_tune`), then `render_preview` once per binding | One revision for the flat list; the precondition holds; the edit changes the request hash, so the renders have `cached` false | 4 | REQ-MCP-020, REQ-MCP-028, REQ-MCP-041 | TEST-MCP-020, TEST-MCP-050, TEST-MCP-028, TEST-MCP-040 |
| 16 | `simulate` (`sim.init`, then `sim.step` of 1200 steps) | Limits are checked before work; the job outcome is returned; progress notifications when a token is given | 1 | REQ-MCP-037, REQ-MCP-007 | TEST-MCP-037, TEST-MCP-007 |
| 17 | `txn_execute` (two `asset.set_export_metadata`) | One revision for the two commands | 1 | REQ-MCP-020, REQ-MCP-028 | TEST-MCP-020, TEST-MCP-028 |
| 18 | `compare_revisions` (one page) | A page of at most 1000 entries | 1 | REQ-MCP-021 | TEST-MCP-021 |
| 19 | `txn_execute` (`export.profile_update`), then `export` (`export.compile`, `export.write`) | Written paths are export-relative and contained; `include_unaccepted` stays false | 2 | REQ-MCP-022, REQ-MCP-030, REQ-MCP-050 | TEST-MCP-022, TEST-MCP-030, TEST-MCP-060 |
| 20 | `promote` (`branch.fast_forward`) | Fast-forward of the base branch with the expected head | 1 | REQ-MCP-026, REQ-MCP-043 | TEST-MCP-026, TEST-MCP-043 |
| 21 | `agent_audit` (answered by the host) | Entries `seq` 1 to 31, none pending; its own entry is `seq` 32 and is not counted | 0 | REQ-MCP-025, REQ-MCP-044 | TEST-MCP-025, TEST-MCP-052 |
| 22 | `agent_close` (entry `seq` 33) | The session is `Closed` with reason `agent_request`; a closed session has no authority | 0 | REQ-MCP-038, REQ-MCP-042 | TEST-MCP-038, TEST-MCP-057 |

The audited counts sum to 31 over the steps 4 to 20. The generated tools of steps 4, 5, 6, 6a and 9 are the names that the
owner's namespace produces under tool-generation.md §2 (the command identifier with `.` replaced by `_`). The preconditions P1 to
P10 of SCN-05 are the starting state of the step map; the connection policy entry of P2 holds `mcp.agent_profile` and `mcp.agent_scope` (security.md §3.4), and the destructive preference of P2 is the value of `mcp.allow_destructive`
that security.md §3.2 reads from `host-config.json`.

## 3. Failure rows

The failure rows F1 to F9 of SCN-05 part 2 are cited by their row letter. Each is run as a separate test against the same starting state. The MCP side of
each row, with its expected result and the TEST-MCP entries that cover it, is:

| SCN-05 row | MCP tool and rule | MCP test |
|---|---|---|
| F1 the 65th open session | `agent_open`, `err:agent.session_limit` (REQ-MCP-038, agent-sessions.md §3.4) | TEST-MCP-038, TEST-MCP-058 |
| F2 stale precondition at step 15 | `txn_execute`, `err:app.precondition_failed` with `retryable` true (REQ-MCP-028) | TEST-MCP-028 |
| F3 an unaccepted asset in the export profile | `export`, `err:export.unaccepted_source` (generic-tools.md §12) | TEST-MCP-022 |
| F4 `include_unaccepted` without the grant | `export`, `err:permission.denied` at decode step 8 with no details (REQ-MCP-050) | TEST-MCP-060, TEST-MCP-057 |
| F5 a destination token outside the export root | `export`, `err:permission.path_refused` (REQ-MCP-030) | TEST-MCP-030, TEST-MCP-062 |
| F6 the human moved `main` | `promote`, `err:branch.head_moved`, then the recovery of agent-sessions.md §7.2 (REQ-MCP-043) | TEST-MCP-026, TEST-MCP-041 |
| F7 a failing step of the locomotion run | `simulate`, the job's `Failed` status read through `job_get` (REQ-MCP-037) | TEST-MCP-037 |
| F8 an evicted render | `resources/read`, `-32002` with `data.uri`, then `render_preview` reproduces the bytes (REQ-MCP-041) | TEST-MCP-040 |
| F9 a call after `agent_close` | any tool, `err:agent.session_closed` with `reason` (REQ-MCP-042, AC-MCP-042.3) | TEST-MCP-057, TEST-MCP-042 |

One MCP rule is exercised by the starting state and by no SCN-05 row: P2 sets `mcp.allow_destructive` to false, so a
destructive tool is refused with `reason = "destructive_not_allowed"` (REQ-MCP-048, TEST-MCP-053).

## 4. Where SCN-05 and the MCP rules differ

These differences are recorded as deficiencies against SCN, which owns the scenario, and are not corrected here.

| SCN-05 text | MCP rule | Deficiency |
|---|---|---|
| Step 2 builds one transaction under the bootstrap actor, `cmd:branch.create` and then `cmd:agent.open`; the actors list and P1 name a bootstrap actor `mcp-boot-<R_boot>` that holds `write.agent` and `write.branch` | `agent_open` is one command, not a transaction, under the reserved actor `bootstrap` that holds no grant; `agent.open` creates the `agent/...` branch in its own transition (agent-sessions.md §3.1, security.md §1, ADR-0818) | DEF-SCN-R8-602 |
| Step 22 gives the payload as `{ reason }` | The payload of `cmd:agent.close` is `{ session, reason }` with `session` host-filled; the tool takes `{ reason }` only (agent-sessions.md §8). The step is correct at the tool level | none |

## 5. Requirement

### REQ-MCP-051 — The worked session maps SCN-05 one to one
- **Statement:** Section 2 has exactly one row for each of the steps 1 to 22 and 6a of SCN-05 part 3, in order, and section 3 has exactly one row for each failure row F1 to F9 of SCN-05 part 2. Every tool named in those rows is a tool of the registry or of the generic set, every requirement and test it cites exists, and the file defines no value that SCN-05 defines.
- **Priority:** must

#### AC-MCP-051.1 — Rows equal the scenario
- **Criterion:** A check over the three SCN-05 files and this file finds 23 step rows and 9 failure rows in the same order as the scenario, finds that every tool name in the `Tool` column and in section 3 is in the tool set of REQ-MCP-016 or REQ-MCP-017 (`tools/list` and `resources/read` are protocol methods and are exempt), finds that every `REQ-MCP-` and `TEST-MCP-` identifier it cites is defined, and finds no `ast_`, `doc_`, `rbd_`, `rev_` or `gin_` identifier text in this file. Zero deviations.
- **Verification:** static-analysis (TEST-MCP-064)
- **Class:** exact

```formal
statement := holds(mcp.step_rows == 23 and mcp.failure_rows == 9 and mcp.rows_in_scenario_order == true)
    & all(T, mcp.worked_tool_name,
        holds(mcp.in_tool_set(T) or array.any(["tools/list", "resources/read"], Same(T))))
    & all(R, mcp.cited_identifier,
        holds(mcp.is_defined(R)))
    & holds(mcp.identifier_text_count(["ast_", "doc_", "rbd_", "rev_", "gin_"]) == 0).
evidence := [static("a check over the three SCN-05 files and this file"), static("a check over the three SCN-05 files and this file"), static("a check over the three SCN-05 files and this file"), static("a check over the three SCN-05 files and this file")].
```
