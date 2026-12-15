# MCP protocol profile

Owner: MCP. Index: [index.md](index.md). Decisions: [ADR-0800](../decisions/ADR-0800.md),
[ADR-0801](../decisions/ADR-0801.md). Binding background: contracts §4, §16; commands.md §2–§4;
queries.md §1; effects-jobs.md §3–§4; domain-events.md §2.

This file fixes the MCP protocol version the application speaks, the JSON-RPC rules, the capability
set, pagination, progress, cancellation, limits and the mapping of every core result onto MCP result
objects. Tool generation is in [tool-generation.md](tool-generation.md); transports and the browser
pairing are in [hosting.md](hosting.md).

## 1. Protocol revision

| Item | Value |
|---|---|
| Revision spoken | `2025-11-25` (MCP specification, stable) |
| Newer revision recorded | `2026-07-28` (published as the latest revision in the MCP changelog; it removes the `Mcp-Session-Id` header, the `initialize` handshake and SSE resumability, and adds `server/discover` and `subscriptions/listen`) |
| Migration rule | Adopting `2026-07-28` requires a new ADR that supersedes ADR-0801. The design in this area does not depend on protocol sessions (§6.1 and [agent-sessions.md](agent-sessions.md) §2), so the migration changes only the transport and handshake code |
| SDK | `rmcp`, the official Rust SDK (`modelcontextprotocol/rust-sdk`). Pinned to `=3.12.1` by `platforms/technology-baseline.md` (PLAT, contract issue C-PLAT-03) |
| Crates | `eidovra-mcp` (message model, descriptors, generation, session logic; core, no transport), `eidovra-mcp-host` (transports, native and pairing server), `eidovra-mcp-bridge` (browser relay). The SDK crate `eidovra-sdk` is requested in [_interfaces.md](_interfaces.md) |

### REQ-MCP-001 — Speak one pinned protocol revision
- **Statement:** The server negotiates protocol revision `2025-11-25` and no other revision. A client that requests another revision receives the list of revisions the server speaks, and the server does not serve requests under a revision it did not negotiate.
- **Priority:** must

#### AC-MCP-001.1 — Negotiation returns the pinned revision
- **Criterion:** An `initialize` request with `protocolVersion` `"2025-11-25"` returns `protocolVersion` `"2025-11-25"`. A request with `"2024-11-05"` or `"2099-01-01"` returns the `protocolVersion` `"2025-11-25"` as the server's supported version, per the lifecycle version-negotiation rule. Zero deviations over the 3 cases.
- **Verification:** mcp-contract (TEST-MCP-001)
- **Class:** exact

```test
kind := mcp_contract.
given := [initialize("2025-11-25"), initialize("2024-11-05"), initialize("2099-01-01")].
do := [send_each].
expect := [protocol_version(response(1)) == "2025-11-25", protocol_version(response(2)) == "2025-11-25", protocol_version(response(3)) == "2025-11-25"].
```

#### AC-MCP-001.2 — Unsupported or missing MCP-Protocol-Version header rejected
- **Criterion:** A Streamable HTTP request whose `MCP-Protocol-Version` header is present and is not `2025-11-25` receives HTTP 400. A request with the header absent receives HTTP 400 as well: this server never falls back to an older revision, because it speaks no other revision (§1 and ADR-0801). A request with the header `2025-11-25` after a successful `initialize` is served. Zero deviations over the 4 cases: the header `2024-11-05`, the header `2099-01-01`, the header absent, and the header `2025-11-25` after a successful `initialize`.
- **Verification:** mcp-contract (TEST-MCP-001)
- **Class:** exact

```test
kind := mcp_contract.
given := [streamable_http_request(header("MCP-Protocol-Version", "2024-11-05")), streamable_http_request(header("MCP-Protocol-Version", "2099-01-01")), streamable_http_request(header_absent("MCP-Protocol-Version")), streamable_http_request_after_initialize(header("MCP-Protocol-Version", "2025-11-25"))].
do := [send_each].
expect := [http_status(response(1)) == 400, http_status(response(2)) == 400, http_status(response(3)) == 400, request_served(response(4)) == true].
```

## 2. JSON-RPC rules

| Rule | Statement |
|---|---|
| J-1 | Messages are UTF-8 JSON-RPC 2.0. An inbound message (a request, notification or response from the client) is at most 4 MiB (4 194 304 bytes); a larger one is answered with JSON-RPC error `-32600` and never parsed further. An outbound response is at most 8 MiB (8 388 608 bytes) serialized, including the image and the text mirror of §5; a response that would be larger is replaced by `err:agent.result_too_large` as a tool result (§6.1). Inbound messages carry no images, so 4 MiB is sufficient for them. |
| J-2 | JSON-RPC batch arrays are rejected with `-32600`. Batching is a per-tool concern (`batch`, [generic-tools.md](generic-tools.md) §3). |
| J-3 | Request ids are strings or integers as sent by the client. A request id is unique per connection while in flight; a duplicate in-flight id is answered `-32600`. |
| J-4 | Only a request's own response, its progress notifications (`notifications/progress` carrying the request's `progressToken`) and a `notifications/cancelled` for it refer to that request. |
| J-5 | Unknown methods return `-32601`. Unknown tool names return `-32602` (protocol error, not a tool result), per the 2025-11-25 tools rule. |
| J-6 | JSON numbers that exceed `2^53 - 1` are carried as decimal strings, as commands.md §2 J5 requires; this applies to every id in every MCP argument and result. |
| J-7 | NaN and infinity are rejected at decoding with a tool execution error (`err:agent.invalid_arguments`, details `field`). |

## 3. Capabilities

The server declares these server capabilities in `initialize`:

```json
{
  "tools": { "listChanged": true },
  "resources": { "subscribe": true, "listChanged": true },
  "prompts": {},
  "logging": {},
}
```

- `prompts` is declared empty: the server ships no prompt templates in version 1. Requests to `prompts/list` return an empty list with no cursor.
- `logging` is declared empty and `logging/setLevel` returns `-32601`. Diagnostics are read through `qry:diag.records`, which is the authoritative log ([diagnostics](../architecture/diagnostics.md)).
- The `completions` capability is not declared and is not served in version 1. Argument completion for enumerated fields is a client-side concern of the payload schema's `enum` values; `completion/complete` returns `-32601`.

The `initialize` result for this server is exactly:

```json
{ "protocolVersion": "2025-11-25",
  "capabilities": { "tools": { "listChanged": true }, "resources": { "subscribe": true, "listChanged": true },
                    "prompts": {}, "logging": {} },
  "serverInfo": { "name": "eidovra", "version": "<crate version>+<registry digest>" } }
```

The client's capabilities are read and stored in the connection record. The server uses only `roots` and `elicitation` when the client declares them; version 1 never sends sampling requests.

## 4. Pagination

### REQ-MCP-003 — Deterministic, paginated tool and resource lists
- **Statement:** `tools/list`, `resources/list` and `resources/templates/list` return results sorted by their name or URI template in byte order, in pages of exactly 100 entries, with an opaque `nextCursor` when more entries exist.
- **Priority:** must

#### AC-MCP-003.1 — Page size and order
- **Criterion:** With 250 visible tools, `tools/list` returns 100, 100, 50 entries across three calls, the `nextCursor` of the first two is present and the last is absent, and the concatenation equals the byte-sorted list of names with no duplicates or omissions. Zero deviations over 10 runs.
- **Verification:** mcp-contract (TEST-MCP-003)
- **Class:** exact

```test
kind := mcp_contract.
given := [visible_tools(250), runs(10)].
do := [tools_list_paged()].
expect := [page_sizes == [100, 100, 50], next_cursor_present_on_first_two == true, next_cursor_absent_on_last == true, concatenation_equals_byte_sorted_names == true, duplicates == 0, omissions == 0].
```

#### AC-MCP-003.2 — Cursor is the last returned key
- **Criterion:** The cursor is the base64url encoding of the last returned name (or URI template). A cursor that does not decode to a key of the list yields `-32602`. A cursor for a key that no longer exists continues from the next key greater than it. Zero deviations over 20 cases.
- **Verification:** unit (TEST-MCP-003)
- **Class:** exact

```formal
statement := all(C, mcp.cursor_case,
        holds(mcp.cursor_of(last_key(C)) == base64url(last_key(C)))
        & (holds(\+ mcp.decodes_to_list_key(C)) => holds(mcp.list_result(C) == RpcError(-32602)))
        & (holds(mcp.decodes_to_removed_key(C)) => holds(first_key(mcp.list_result(C)) == mcp.next_key_after(list(C), mcp.decoded_key(C))))).
evidence := sampled(gen.CursorCase, 20).
```

## 5. Tool results

### REQ-MCP-005 — Every tool result carries structured and text content
- **Statement:** A successful `tools/call` result carries `structuredContent` conforming to the tool's output schema and one `text` content item whose text is the canonical JSON serialization of the same value (tool-generation.md §4). A failed call carries `isError: true`, a `structuredContent` conforming to `type:McpErrorPayload`, and one `text` item with the same JSON.
- **Priority:** must

#### AC-MCP-005.1 — Text mirrors structured content
- **Criterion:** For every tool and 1000 generated calls, `JSON.parse(content[0].text)` deep-equals `structuredContent`. Zero differences.
- **Verification:** mcp-contract (TEST-MCP-005)
- **Class:** exact

```test
kind := mcp_contract.
given := [every_generated_tool, generated_calls(1000)].
do := [call_each_generated_tool()].
expect := [json_parse_of_text_deep_equals_structured_content == true].
```

#### AC-MCP-005.2 — Output validates against output schema
- **Criterion:** For every generated tool and 1000 successful calls, `structuredContent` validates against the tool's `outputSchema` (JSON Schema 2020-12). Zero violations.
- **Verification:** mcp-contract (TEST-MCP-005)
- **Class:** exact

```test
kind := mcp_contract.
given := [every_generated_tool, successful_calls(1000)].
do := [call_each_generated_tool_successfully()].
expect := [structured_content_validates_output_schema == true].
```

## 6. Errors

### 6.1 Protocol errors and tool execution errors

| Situation | MCP representation |
|---|---|
| Malformed JSON-RPC, unknown method, unknown tool name, cursor not a list key | JSON-RPC error: `-32600`, `-32601`, `-32602` |
| Method not allowed for negotiated revision | `-32601` |
| Internal fault in the host (bug) | `-32603`, message `internal error`, no detail beyond the diagnostic id |
| Tool input does not validate against the generated input schema, a reserved key is malformed, or the arguments JSON is not an object | Tool execution error: `isError: true`, `err:agent.invalid_arguments`, `details.pointer` = JSON pointer of the first failure (tool-generation.md §5) |
| A `CommandError` or `QueryError` from the core | Tool execution error with the core code, message, path and details unchanged |
| Permission denied | Tool execution error with the SEC code (for example `err:permission.denied`, owned by SEC) |
| Result larger than 8 MiB | Tool execution error `err:agent.result_too_large` |

The 2025-11-25 rule that clients SHOULD show tool execution errors to the model is what makes
invalid arguments self-correctable, which is why input validation is a tool execution error and
not a protocol error.

### 6.2 McpErrorPayload

### type:McpErrorPayload

- **Owner:** MCP

```rust
#[derive(Serialize, Deserialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct McpErrorPayload {
    pub code: String,                    // ErrorCode text without the err: prefix, e.g. "app.precondition_failed"
    pub message: String,                 // English, one sentence (commands.md E2)
    pub path: Vec<PathSegment>,          // commands.md §4; a JSON pointer is given in details.pointer when known
    pub details: ErrorDetails,           // commands.md §4; keys fixed per err: row
    pub command: Option<String>,         // cmd: or qry: id that failed, e.g. "layer.create"
    pub retryable: bool,                 // true exactly for the codes of §6.3 marked true
}
```

`code` is the `ErrorCode` text (ARCH ADR-0104), so MCP never re-encodes a code. `retryable` is
derived by MCP from the code table in §6.3 and is never supplied by the core.

### 6.3 Retryability table

| Code | `retryable` | Agent action |
|---|---|---|
| `app.precondition_failed` | true | Re-read the document head with `query` (`branch.list`) and resubmit with the new revision |
| `agent.too_many_inflight` | true | Wait for an outstanding call to finish and resubmit |
| `agent.browser_not_connected` | true | Wait until the bridge reconnects, then resubmit. A state-changing call is resubmitted only with a document precondition (agent-sessions.md §5.4) |
| `job.table_full` | true | Wait for jobs to finish, or cancel one |
| all others | false | Change the arguments or the state before resubmitting |

`retryable` is derived by MCP from this table only; the core never supplies it. The table is the complete list of codes
that MCP can return with `retryable = true`.

## 7. Progress and long-running work

### REQ-MCP-007 — Progress for job-backed calls
- **Statement:** When a `tools/call` request carries `_meta.progressToken`, every change of the progress of a job requested by that call is sent as `notifications/progress` on that request, with `progress` equal to `Progress.done` and `total` equal to `Progress.total` (`0` means unknown and is sent as `total` omitted), in the order the job reports them.
- **Priority:** must

#### AC-MCP-007.1 — Progress is monotone and ordered
- **Criterion:** For a job reporting 1000 steps, the client receives progress notifications whose `progress` values are non-decreasing and whose last value equals `total`; the number of notifications is at most one per job step and at least one. Zero violations over 100 jobs.
- **Verification:** integration (TEST-MCP-007)
- **Class:** exact

```test
kind := integration.
given := [job_reporting_steps(1000), progress_token_present, jobs(100)].
do := [run_each_job()].
expect := [progress_values_non_decreasing == true, last_progress == total, progress_notifications =< 1000, progress_notifications >= 1].
```

#### AC-MCP-007.2 — Calls without a progress token send no progress
- **Criterion:** A `tools/call` without `_meta.progressToken` receives zero `notifications/progress` messages. Zero violations over 100 calls.
- **Verification:** integration (TEST-MCP-007)
- **Class:** exact

```test
kind := integration.
given := [tools_call_without_progress_token, calls(100)].
do := [call_each()].
expect := [progress_notifications == 0].
```

### 7.1 Waiting for jobs

Commands return when they are applied; the jobs they request run later (effects-jobs.md §3). A
generic tool that is defined to produce a result (`render_preview`, `simulate`, `export`) waits for
its job for at most `timeout_ms` (default 10 000, maximum 60 000, minimum 0). When the job is
`Done` within the wait, the result is returned. Otherwise the call returns an ordinary result with
`status: "running"`, the `job` id and the `qry:job.get` hint, and `isError` is false. The job keeps
running after the call returns. A `timeout_ms` above 60 000 is `err:agent.invalid_arguments`.

## 8. Cancellation

### REQ-MCP-008 — Cancellation stops waiting and cancels only the call's own jobs
- **Statement:** A `notifications/cancelled` for an in-flight `tools/call` stops the host's wait for the call. Jobs whose `requested_by` command is the call's command id are cancelled with `cmd:job.cancel`. A cancellation never undoes an applied command: a command already applied stays applied and its revision remains in history.
- **Priority:** must

#### AC-MCP-008.1 — Cancel stops the wait and the call's job
- **Criterion:** In 100 trials, a `render_preview` whose job is `Running` is cancelled with `notifications/cancelled`; the host sends no response for the request, and a `qry:job.get` issued by the test driver after the cancellation notification has been written returns `status = Cancelled` in 100 of 100 trials. A job requested by a different call is unaffected in 100 of 100 trials. The bound is the ordering of the test driver, not a count of scheduler steps. Zero violations.
- **Verification:** integration (TEST-MCP-008)
- **Class:** exact

```test
kind := integration.
given := [trials(100), render_preview_job_running, job_requested_by_different_call].
do := [cancel_render_preview_with_notifications_cancelled(), job_get_after_cancellation_written()].
expect := [response_sent_for_cancelled_request == 0, cancelled_job_status_count == 100, other_call_job_unaffected_count == 100].
```

#### AC-MCP-008.2 — Cancel does not undo a command
- **Criterion:** A `layer_create` call cancelled after its envelope was applied leaves the layer in the document, and the document head revision advanced by exactly 1. Zero violations over 100 trials.
- **Verification:** integration (TEST-MCP-008)
- **Class:** exact

```test
kind := integration.
given := [layer_create_calls(100), cancellation_after_envelope_applied].
do := [cancel_each_call()].
expect := [layer_present_in_document == true, head_revision_advance == 1].
```

A cancellation received before the runtime dequeues the envelope prevents the dequeue: the host
checks the call's cancelled flag when the envelope is taken from the inbox, so the command is not
applied. The order is therefore: cancelled before dequeue, not applied; cancelled after dequeue,
applied.

## 9. Subscriptions and notifications

### REQ-MCP-010 — Bounded event subscriptions
- **Statement:** A client subscribes to domain events through the `subscribe` generic tool ([generic-tools.md](generic-tools.md) §8) or to resource URIs through `resources/subscribe`. Each session holds at most 256 subscriptions. A subscription filters the bus events of domain-events.md §2 and delivers `notifications/resources/updated` for each affected subscribed URI, coalesced as resources.md §4 states, and `notifications/tools/list_changed` when the granted tool set changes.
- **Priority:** must

#### AC-MCP-010.3 — Coalescing bounds the notifications of a long job
- **Criterion:** A job of 1000 progress steps, run with its job URI subscribed, produces at most 65 `notifications/resources/updated` for that URI (one per 16 progress steps, plus one per status change: Queued to Running, Running to Done), and the last notification is sent after the final status. Diagnostics appended by a runtime turn produce at most one notification per URI per turn. Zero violations over 20 runs.
- **Verification:** integration (TEST-MCP-045)
- **Class:** exact

```test
kind := integration.
given := [job_with_progress_steps(1000), job_uri_subscribed, runs(20)].
do := [run_job_to_done()].
expect := [job_uri_notifications =< 65, max_notifications_per_uri_per_turn =< 1, last_notification_after_final_status == true].
```

#### AC-MCP-010.1 — Subscription limit
- **Criterion:** The 257th subscription in one session returns `err:agent.subscription_limit` with details `limit = 256`. Zero deviations over 10 trials.
- **Verification:** unit (TEST-MCP-010)
- **Class:** exact

```formal
statement := all(S, mcp.session_with_full_subscriptions,
        holds(mcp.subscribe_result(S) == Err("agent.subscription_limit") and error_detail(mcp.subscribe_result(S), "limit") == 256 and array.len(subscriptions(S)) == 256)).
evidence := sampled(gen.SessionWithFullSubscriptions, 10).
```

#### AC-MCP-010.2 — Lagged delivered as an update
- **Criterion:** When the bus reports `Lagged { dropped }` for a session, the host sends `notifications/resources/updated` for every subscribed URI with `_meta.lagged = dropped`, so the client re-reads them. Zero events are dropped silently over 100 overflow trials.
- **Verification:** integration (TEST-MCP-045)
- **Class:** exact

```test
kind := integration.
given := [bus_reports_lagged(dropped), subscribed_uris, overflow_trials(100)].
do := [overflow_session_bus()].
expect := [resources_updated_sent_for_every_subscribed_uri == true, meta_lagged_equals_dropped == true, silently_dropped_events == 0].
```

## 10. Render results

### REQ-MCP-011 — Rendered previews are image content
- **Statement:** `render_preview` and the `eidovra://render/...` resource return the PNG as an image content item (`type: "image"`, `mimeType: "image/png"`, `data` base64) in the same result as the structured metadata. The PNG is produced by the canonical renderer and encoded by EXP's PNG encoder with fixed settings, so identical requests give identical bytes.
- **Priority:** must

#### AC-MCP-011.1 — Identical requests give identical bytes
- **Criterion:** Two `render_preview` calls with the same arguments on the same revision return PNG byte-identical payloads (SHA-256 equal). Zero differences over 50 pairs.
- **Verification:** golden-image (TEST-MCP-011)
- **Class:** exact

```test
kind := golden_image.
given := [render_preview_arguments_and_revision_fixed, pairs(50)].
do := [render_preview_first(), render_preview_second()].
golden := render_preview_first_png.
tolerance := exact.
expect := [png_sha256_equal == true].
```

#### AC-MCP-011.2 — Size limits
- **Criterion:** A PNG above 4 194 304 bytes returns `err:agent.result_too_large`. A render that REN refuses (`err:render.limit_exceeded` of `cmd:render.canonical`) is mapped unchanged. A PNG of exactly 4 194 304 bytes produces a serialized response of at most 8 MiB (its base64 form is 5 592 408 bytes, plus the text mirror and envelope), so the response is sent. Zero deviations over 20 cases.
- **Verification:** unit (TEST-MCP-046)
- **Class:** exact

```formal
statement := all(P, mcp.render_png_case,
        (holds(png_bytes(P) > 4194304) => holds(mcp.render_preview_result(P) == Err("agent.result_too_large")))
        & (holds(ren_refused(P)) => holds(mcp.render_preview_result(P) == mcp.ren_result(P)))
        & (holds(png_bytes(P) == 4194304) => holds(mcp.serialized_response_bytes(P) =< 8388608 and mcp.response_sent(P)))).
evidence := sampled(gen.RenderPngCase, 20).
```

## 11. Limits

| Quantity | Limit | Error when exceeded |
|---|---|---|
| Inbound JSON-RPC message | 4 MiB | `-32600` |
| Outbound serialized response | 8 MiB | `err:agent.result_too_large` (as the tool result) |
| Tools per list page | 100 | paging, not an error |
| Tool calls in flight per agent session | 8 | `err:agent.too_many_inflight` (`limit = 8`) |
| Subscriptions per session | 256 | `err:agent.subscription_limit` |
| Agent sessions per host | 64 | `err:agent.session_limit` (`limit = 64`) |
| Generic `timeout_ms` | 0 to 60 000 | `err:agent.invalid_arguments` |
| Transaction length | 4096 | `err:txn.too_many_commands` (ARCH) |

### REQ-MCP-037 — Protocol limits are enforced before work starts
- **Statement:** Every limit of §11 is checked before the work it bounds starts, and a violation returns the error of §11 without partial effects.
- **Priority:** must

#### AC-MCP-037.1 — Limits checked before work
- **Criterion:** For each row of §11, a generated violating request returns the stated error, and the document hash and the audit ring are unchanged afterwards (no partial application, no partial result). Zero violations over 10 cases per row.
- **Verification:** integration (TEST-MCP-037)
- **Class:** exact

```test
kind := integration.
given := [limit_rows_of_section_11, generated_violating_requests(per_row(10))].
do := [send_each_violating_request()].
expect := [stated_error_returned == true, document_hash_unchanged == true, audit_ring_unchanged == true, partial_applications == 0].
```

## 12. Interaction behaviour

MCP clients act as the human in the loop only through the permission model of
[security.md](security.md): a granted capability is the consent, and the host never prompts. The one
exception is the native app's confirmation before a human grant of `export.unaccepted` (security.md §3.3, REQ-MCP-050), which
the app shows, not MCP. The host writes every tool call to the audit log (agent-sessions.md §6) before the command is applied.

## 13. Requirements index

REQ-MCP-001, 003, 005, 007, 008, 010, 011, 037 are defined in this file; the others are in the topic
files listed in [index.md](index.md). Tests: [tests.md](tests.md).
