# Generic MCP tools

Owner: MCP. Index: [index.md](index.md). Decisions: [ADR-0801](../decisions/ADR-0801.md) (generic tools are adapters
over generated tools and core queries, never a second command surface), [ADR-0010](../decisions/ADR-0010.md),
[ADR-0812](../decisions/ADR-0812.md) (render preview is command-backed), [ADR-0809](../decisions/ADR-0809.md)
(every tool except `agent_open` needs an agent session).

Generated tools (tool-generation.md) expose one command or query each. The generic tools add what a generated tool
cannot express: several commands atomically, several calls in one request, a dry-run preview with validation,
multi-query reads, subscriptions, previews, revision comparison, simulation, validation and export. Every generic tool
builds ordinary envelopes or queries; none has a handler of its own in the core. Their names are fixed
(tool-generation.md §2.3).

## 1. Common rules

| Rule | Statement |
|---|---|
| G-1 | Each generic tool passes through the decoding pipeline of tool-generation.md §5 and requires an agent session carried as stated in agent-sessions.md §2.2 and §2.4 (ADR-0809), never as an argument. Its input schema is written in this file and is the only schema of that tool. |
| G-2 | A generic tool that changes state records one audit entry per envelope it submitted, and returns the outcome of each envelope in its output. |
| G-3 | A generic tool never bypasses capability checks: it requires the union of the capabilities of every generated tool or command it composes (security.md §2.1, rule M-11). |
| G-4 | `readOnlyHint` is true only for `query`, `validate`, `compare_revisions`, `dry_run` and `subscribe`, which change no project, document, session or interface state. `txn_execute`, `batch`, `promote`, `render_preview`, `simulate` and `export` have `readOnlyHint` false. |
| G-5 | Every timeout is `timeout_ms` in `0..=60000` with default `10000` (protocol.md §7.1). A value outside the range is `err:agent.invalid_arguments` with `field = "timeout_ms"`. |

## 2. txn_execute

`txn_execute` accepts a `TxnTemplate` and an `expected_plan_hash` (`architecture/bulk-operations.md` §3). `txn_plan` is not a new generic tool: it is the generated tool of `qry:txn.plan`, so the fixed generic set of REQ-MCP-017 is unchanged (WG-6849 integration, request R-15 of the architecture slice).


Atomic batch of commands, submitted as one flat transaction. The commands run on the branch bound to the session actor,
so no checkout is added (agent-sessions.md §5.1, rulings R4.2).

Input schema:

```json
{
  "type": "object",
  "required": ["commands"],
  "additionalProperties": false,
  "properties": {
    "precondition": { "$ref": "#/$defs/Precondition" },
    "dry_run": { "type": "boolean", "default": false },
    "commands": { "type": "array", "minItems": 0, "maxItems": 4096,
                  "items": { "$ref": "#/$defs/CommandJson" } }
  }
}
```

`CommandJson` is the JSON shape `{"cmd": "<ns>.<verb>", "args": {...}}` of commands.md §2, with the payload schemas of
the generated tools (`args` is validated by the same decoder). The envelope is `cmd:txn.apply` over the flat list
`[c1, ..., cn]`, with `n` at most 4096, the ARCH limit on one transaction. A list of zero commands builds no envelope:
the output is `applied = false` with `result.applied_commands = 0`. A `cmd:txn.apply` item inside `commands` is rejected
by ARCH with `err:txn.nested_transaction` at its index.

Output: `CommandOutcome` (tool-generation.md §4.1) with `result = {"applied_commands": n}`.

Description. The `description` of the tool `txn_execute` (and of the generated tool `txn_apply`, tool-generation.md §7) ends with the fixed sentence: "A transaction of more than 100 sub-commands (`UI_INLINE_TXN_COMMANDS_MAX`) is routed to the headless host or to a job and is never applied in the native frame loop." The routing it states is the rule of hosting.md §1.1 (ADR-1081, performance/_interfaces.md row MCP).

Errors: every error of a sub-command, with its path beginning at the failing command's position in `commands`; `err:txn.too_many_commands`; `err:agent.invalid_arguments`.

Undo: one undo step for the whole call (PER records one revision for the transaction, ARCH transition.md §4.3).

Surfaces: MCP tool `txn_execute`; CLI `eidovra-headless batch --atomic` (cli.md §6).

### REQ-MCP-020 — txn_execute is atomic and flat
- **Statement:** `txn_execute` applies all commands or none, as one flat `cmd:txn.apply` whose only transaction is the envelope itself, and rejects nested transactions before any command runs.
- **Priority:** must

#### AC-MCP-020.1 — Failure leaves state unchanged
- **Criterion:** For 1000 random transactions of length 1 to 50 with one failing command, the document hash after the call equals the hash before, and the error path begins with the failing command's position. Zero violations.
- **Verification:** property (TEST-MCP-020)
- **Class:** exact

```formal
statement := all(T, mcp.txn_case,
        holds(document.object_hash(mcp.state_after_txn(T), project(T), document(T)) == document.object_hash(state(T), project(T), document(T))
            and array.get(command.error_path(cmd:txn.apply(commands(T))), 0) == Index(failing_index(T)))).
evidence := sampled(gen.TxnCase, 1000).
```

#### AC-MCP-020.2 — One revision, one flat list
- **Criterion:** For 200 `txn_execute` calls of 1 to 50 commands that all succeed on a session branch, the revision count of that branch increases by exactly 1 per call, and the envelope contains exactly the submitted commands in order with no `branch.checkout` (R4.2). Zero violations.
- **Verification:** integration (TEST-MCP-050)
- **Class:** exact

```test
kind := integration.
given := [txn_execute_calls(200, length(1, 50), all_succeed_on_session_branch)].
do := [txn_execute_each_call()].
expect := [revision_count_increase_per_call == 1, envelope_commands == submitted_commands_in_order, envelope_checkout_count == 0].
```

#### AC-MCP-020.3 — Large transactions never reach the native frame loop
- **Criterion:** The `description` of `txn_execute` ends with the sentence of §2. For 100 `txn_execute` calls of 101 to 4096 commands, served by the native app, the runtime trace records zero applications of those envelopes in the native frame loop, and each is applied by the off-frame turn of architecture/runtime.md section 2.1 (hosting.md §1.1); for 100 calls of 1 to 100 commands the envelope is applied in the ordinary turn. Zero violations.
- **Verification:** integration (TEST-MCP-050)
- **Class:** exact

```test
kind := integration.
given := [txn_execute_calls(100, length(101, 4096), served_by_native_app), txn_execute_calls(100, length(1, 100), served_by_native_app), description_of(txn_execute)].
do := [run_each_call_with_runtime_trace()].
expect := [description_ends_with_section_2_sentence == true, native_frame_loop_applications == 0, large_applied_in_off_frame_turn == true, small_applied_in_ordinary_turn == true].
```

## 3. batch

Non-atomic sequence of tool calls in one request. Each item is an independent call with its own envelope and CommandId,
applied in order by the runtime.

Input schema: `{ "stop_on_error": boolean (default true), "items": [ {"tool": string, "arguments": object} ] }` with `items` length 1 to 256.

| Rule | Statement |
|---|---|
| B-1 | Items are applied in array order; each item is decoded by tool-generation.md §5 when it is reached, not earlier. |
| B-2 | With `stop_on_error = true` the first failing item ends the batch; later items are not decoded. With `false` every item runs. |
| B-3 | `batch` inside `batch`, and `subscribe`, are rejected per item with `err:agent.invalid_arguments`. |
| B-4 | Items are not atomic. Use `txn_execute` for atomicity. |
| B-5 | The batch result is a list in item order: `{"index": i, "tool": name, "isError": bool, "structuredContent": ...}`. |
| B-6 | Each item's session is the batch's (the one carried by the request); an item may not carry a session of its own. |

Errors: `err:agent.invalid_arguments` for the batch shape (`field` = `items[i]`). Item errors are in the per-item results.

Undo: one undo step per successful state-changing item (each is a top-level command).

Surfaces: MCP tool `batch`; CLI `eidovra-headless batch <file>` (cli.md §6).

### REQ-MCP-018 — batch is ordered, bounded and non-atomic
- **Statement:** `batch` applies its items in order, stops at the first failure when `stop_on_error` is true, rejects nested batches and subscriptions, and returns one result per applied item.
- **Priority:** must

#### AC-MCP-018.1 — Order, stop and nesting
- **Criterion:** For 200 generated batches of length 1 to 256 with one failing item at index i, with `stop_on_error = true` the result list has exactly `i + 1` entries and items after i are not applied (document hash unchanged after i); with `false` the list has the full length. Nested `batch` is rejected at its index. Zero violations.
- **Verification:** integration (TEST-MCP-018)
- **Class:** exact

```test
kind := integration.
given := [generated_batches(200, length(1, 256), one_failing_item_at(failing_index))].
do := [run_batch_with_stop_on_error(true), run_batch_with_stop_on_error(false), submit_batch_with_nested_batch_at_index()].
expect := [result_list_length_stop_true == failing_index + 1, items_after_failure_applied == 0, document_hash_unchanged_after_failure == true, result_list_length_stop_false == full_length, nested_batch_rejected_at_index == true].
```

## 4. dry_run

Runs `txn_execute` with `ExecutionMode::DryRun` and validates the projected state.

Input: `txn_execute` input with `dry_run` forced to true.

Algorithm:
1. Build the flat list of §2 and call `transition` in DryRun (runtime R4). The runtime keeps the result as its preview slot, outside `AppState` (ARCH runtime.md R4); the preview is never read by `transition` or `query`.
2. If the transition returned `Err`, return that error.
3. Run `qry:validate.project` on the preview state (queries answer from any state value, queries.md §5).
4. Return the outcome with `effects` (ARCH `describe_effects`) and `validation` = the `qry:validate.project` result.

Output: `CommandOutcome` with `applied: false` and `result = { "applied_commands": n, "validation": <ValidationReport> }`.
`ValidationReport` is DATA's query result type (ADR-0208).

### REQ-MCP-019 — Dry run validates without changing state
- **Statement:** A `dry_run` call changes no state, runs no effect, and reports the validation of the projected state in the same response as the effects it would produce.
- **Priority:** must

#### AC-MCP-019.1 — No state change and no effect run
- **Criterion:** Over 200 `dry_run` calls, the document `ContentHash` and the revision list are unchanged, the runtime's effect runner records zero invocations, and the response `validation` equals `qry:validate.project` run separately on the same preview state. Zero violations.
- **Verification:** integration (TEST-MCP-019)
- **Class:** exact

```test
kind := integration.
given := [dry_run_calls(200)].
do := [dry_run_each_call()].
expect := [document_content_hash_unchanged == true, revision_list_unchanged == true, effect_runner_invocations == 0, response_validation == qry:validate.project(preview_state)].
```

## 5. query

Reads several queries in one call, or one query by name.

Input: `{ "queries": [ {"query": "<ns>.<noun>", "args": {...}} ] }`, length 1 to 64.

Output: `{ "results": [ {"query": name, "isError": bool, "result": ... or "error": McpErrorPayload} ] }`.

Rules: each query is answered from the same state value (one runtime turn, R5), so the results are mutually consistent.
A query error does not fail the other queries. A query on a host-only name is rejected like an unknown tool. The host-answered
query `agent.audit` (agent-sessions.md §10) is accepted and answered from the host log in the same request. Each query is
submitted as `QueryEnvelope { actor: <session actor>, request }` (rulings R2.2), so `query` authorizes it as data.

Surfaces: MCP tool `query`; CLI `eidovra-headless query <ns.noun> --json <args>` (for the one-shot CLI actor, cli.md §4.1).

## 6. promote

Moves the session's experimental branch into its base branch (agent-sessions.md §7.2).

Input: `{ "document": Id, "source_branch": string, "target_branch": string, "expected_target_head": RevisionId }`.

Composition: one `cmd:branch.fast_forward` ({document, source, target, expected_head}) as the only command of a transaction. No branch binding is used, because the branches are arguments. The envelope carries the session actor. The generated tool `branch_fast_forward` (ADR-0800) is the same command under its generated name; `promote` is the generic name (ADR-0814).

Target rule: `target_branch` must equal the session's `base_branch`. Any other value is `err:agent.invalid_arguments`
(field `target_branch`) before the envelope is built (REQ-MCP-043).

Errors: PER's `err:branch.head_moved` (details `expected`, `actual`) when the target head is not `expected_target_head`; PER's `err:branch.not_fast_forward` when the target is not an ancestor of the source; `err:permission.denied` without `branch.promote`; `err:agent.invalid_arguments` for the target rule above.

Output: `CommandOutcome` with `result = { "target_head": RevisionId }`.

Undo: one undo step on the target branch (PER records one revision for the fast-forward).

Surfaces: MCP tool `promote`; CLI `eidovra-headless promote` (cli.md §4.5).

## 7. render_preview

Shows a render of a render binding with the canonical renderer (REN). It is a command-backed tool (ADR-0812): it submits
REN's `cmd:render.canonical` and waits for its job.

Input:

| Field | Type | Rule |
|---|---|---|
| `document` | `Id<Document>` (DATA) | required; the document that holds the binding (REN R3.6: commands carry the document) |
| `binding` | `Id<RenderBinding>` (REN) | required; the binding fixes the view, the source, the size and the art direction (REN) |
| `frame` | integer ≥ 0 | default 0; the frame of the binding's `frame_range`, and must lie in it (`err:render.invalid_time` otherwise) |
| `timeout_ms` | integer 0..=60000 | default 10000 (G-5) |

There is no `scale` input. Canonical output is at zoom 1 (rendering/camera.md; ADR-0016 integer pipeline); integer zoom
belongs to export (EXP `export --scale`, cli.md §5), so a scale here would have no REN field to reach.

Algorithm:
1. Build the REN request of the binding and frame. Its `ContentHash` is the request hash (REN; it includes the content hash of every input the render reads, resources.md §1.2).
2. Ask REN's `qry:render.cache_status` for the request hash. If the output is in the derived store, return it with `cached = true` and submit nothing.
3. Otherwise submit `cmd:render.canonical { document, binding, frames = Some(FrameRange { first: frame, last: frame }) }` through the generated path, with `document` and `binding` from the input, and wait for its `CanonicalRender` job up to `timeout_ms`.
4. On `Done`, return the PNG as image content (protocol.md REQ-MCP-011) and the structured result below with `status = "done"`.
5. On timeout, return `status = "running"` with the `job` id and the request hash; `isError` is false. The job keeps running after the call returns.

Output schema (`RenderPreviewResult`, structured content; not a `CommandOutcome`):

| Field | Type | Presence |
|---|---|---|
| `status` | `"done"` or `"running"` | always |
| `content_hash` | 64 lowercase hex | always (the request hash) |
| `cached` | boolean | always; true only when step 2 found the output |
| `frame` | integer | always |
| `resource_uri` | `eidovra://render/<content_hash>` | when `status = "done"` |
| `width`, `height` | integers | when `status = "done"` (the output size, REN) |
| `job` | JobId text | when `status = "running"` |

Errors: the errors of `cmd:render.canonical` (REN: `err:render.not_found`, `err:render.invalid_time`, `err:render.limit_exceeded`, `err:document.not_found`, `err:document.not_open`); `err:agent.invalid_arguments` (`timeout_ms`, `frame`); `err:agent.result_too_large` when the PNG exceeds 4 194 304 bytes (protocol.md AC-MCP-011.2, the one trigger for this tool; the 8 MiB serialized bound of protocol.md §11 is a separate, general case).

Tool name: the name `render_preview` belongs to this generic tool only. REN's interactive preview command is `cmd:render.request_preview`, whose generated tool is `render_request_preview` (rendering/commands.md), and the lint MCP-LINT-004 keeps the two apart (tool-generation.md §2.3, AC-MCP-012.4).

Undo: not undoable (the derived store is never undone; ARCH contracts §3 and REN `cmd:render.canonical`).

The PNG is the canonical output of the integer pixel pipeline (ADR-0016). The GPU viewport produces the same bits for the
same binding, so no tolerance applies to any comparison of the two.

Surfaces: MCP tool `render_preview`; CLI `eidovra-headless render` (headless.md §3).

### REQ-MCP-041 — Render cache and eviction
- **Statement:** A render request whose output is in the derived store is served without a job, and a resource read of a render whose output was evicted is answered with `-32002`, not with a silent re-render.
- **Priority:** must

#### AC-MCP-041.1 — Cache hit submits nothing
- **Criterion:** For 200 `render_preview` calls where the second call repeats the first, the second result has `cached = true` and the job count of the runtime increases by 0; the PNG bytes of both calls are equal (SHA-256). Zero violations.
- **Verification:** integration (TEST-MCP-040)
- **Class:** exact

```test
kind := integration.
given := [render_preview_calls(200, second_call_repeats_first)].
do := [render_preview_first(), render_preview_second()].
expect := [second_result_cached == true, runtime_job_count_increase == 0, bytes_equal(png_first, png_second)].
```

#### AC-MCP-041.2 — Input edit changes the hash
- **Criterion:** For 100 generated assets, an edit of any input the render reads (a node transform, a component value, the art direction) changes the request hash of the binding's render, and no call after the edit returns the pre-edit output with `cached = true`. Zero violations.
- **Verification:** integration (TEST-MCP-040)
- **Class:** exact

```test
kind := integration.
given := [generated_assets(100), edit(any_render_input)].
do := [render_preview_before_edit(), apply_edit(), render_preview_after_edit()].
expect := [request_hash_changed == true, post_edit_cached_pre_edit_output == 0].
```

#### AC-MCP-041.3 — Evicted render read
- **Criterion:** For 100 renders evicted from the derived store by the store's limit, `resources/read` of their `eidovra://render/` URI returns `-32002` with `data.uri` set, and a subsequent `render_preview` of the same binding reproduces the same PNG bytes. Zero violations.
- **Verification:** integration (TEST-MCP-040)
- **Class:** exact

```test
kind := integration.
given := [renders_evicted_by_store_limit(100)].
do := [resources_read(eidovra_render_uri), render_preview_same_binding()].
expect := [resources_read_error_code == -32002, data_uri_set == true, rerender_png_bytes_equal == true].
```

## 8. subscribe

Input: `{ "action": "subscribe" | "unsubscribe", "subscription": string (for unsubscribe), "filter": { "kinds": [ "command_applied" | "job_changed" | "timer_fired" | "owned:<ns>.<name>" ], "uris": [ uri ] } }`.

Output: `{ "subscription": string }` on subscribe. The subscription id is a 16-character lowercase hex value from the host's CSPRNG, unique per session.

Rules: subscriptions are host resources (ARCH domain-events.md B4); they are not in `AppState`. Each session holds at most 256 (protocol.md §11). Events arrive as protocol.md §9 describes, coalesced as resources.md §4 states. A subscription requires `read.ns` for each kind (security.md §2.1, M-10).

Surfaces: MCP tool `subscribe`. The CLI has no subscription surface; it is one-shot (cli.md §4.5). A client that needs events of another process subscribes through the running MCP host.

## 9. compare_revisions

Input: `{ "document": Id, "from": RevisionId, "to": RevisionId, "scope": "document" | "project", "cursor": string (optional) }`.

Composes PER's `qry:revision.diff` (PER owns the diff; revisions are immutable). Each entry lists a changed id with `kind` (`added`, `removed`, `modified`) and the `ContentHash` before and after.

Output: `{ "entries": [...], "nextCursor": string (absent on the last page) }`.

Bounds: at most 1000 entries per page; pages continue with `nextCursor`. Comparing identical revisions returns zero entries. An unknown revision id returns PER's `err:revision.not_found`.

### REQ-MCP-021 — Revision comparison is bounded and paginated
- **Statement:** `compare_revisions` returns at most 1000 entries per call, in ascending id order, and the concatenation of all pages equals the full diff without duplicates.
- **Priority:** must

#### AC-MCP-021.1 — Pages concatenate to the full diff
- **Criterion:** For diffs of 0, 1, 1000, 1001 and 5000 entries the paged results concatenate to the full diff in ascending id order with zero duplicates or omissions. Zero violations over 100 diffs.
- **Verification:** integration (TEST-MCP-021)
- **Class:** exact

```test
kind := integration.
given := [diffs_of_entries(0, 1, 1000, 1001, 5000), trials(100)].
do := [compare_revisions_paged_each_diff()].
expect := [pages_concatenate_to_full_diff == true, order_ascending_by_id == true, duplicate_entries == 0, omitted_entries == 0].
```

Surfaces: MCP tool `compare_revisions`; CLI `eidovra-headless revisions diff <from> <to>` (cli.md §4.5).

## 10. simulate

Runs a physics simulation through PHY's sandbox commands (PHY `cmd:sim.init`, `cmd:sim.step`; physics/commands.md §3).

Input:

```json
{
  "source": { "asset": "<Id Asset>" } | { "scene": "<Id Scene>" },
  "steps": 1,
  "timeout_ms": 10000 }
```

`steps` is an integer in `1..=100000`. `source` is exactly one of the two forms (DATA and ENV ids).

Composition: `cmd:sim.init` with the source (replacing any session simulation, PHY), then `cmd:sim.step { count = steps }`.
Both are sandbox commands with no document target. The result of `sim.step` is `SimReceipt::Stepped` or, when `steps`
exceeds PHY's inline limit, `SimReceipt::JobStarted`; the tool waits for the job up to `timeout_ms`.

Output schema (`SimulateResult`):

| Field | Type | Presence |
|---|---|---|
| `status` | `"done"` or `"running"` | always |
| `final_step` | integer | when `status = "done"` |
| `events` | integer (events of the final step) | when `status = "done"` |
| `job` | JobId text | when `status = "running"` |

The simulation is deterministic: the same source and step count give the same state at the same step (PHY, contracts §8).
Wall-clock time never enters the run.

Errors: PHY's `err:sim.*` codes (for example `err:sim.not_initialised`, `err:sim.limit_exceeded`), DATA's `err:asset.not_found`, ENV's `err:scene.not_found`; `err:agent.invalid_arguments` for `steps` out of range or a `source` with both or neither form.

Undo: none (session state, PHY).

Surfaces: MCP tool `simulate`; CLI `eidovra-headless sim run` (cli.md §4.5).

## 11. validate

Input: `{ "scope": "asset" | "document" | "project", "id": Id (asset and document scopes) }`.

Output: `{ "result": <ValidationReport> }` from `qry:validate.asset`, `qry:validate.document` or `qry:validate.project` (DATA, data-model/operations.md). Validation never changes state and produces no revision.

Surfaces: MCP tool `validate` (generic); the generated tools `validate_asset`, `validate_document` and `validate_project` are the same queries.

## 12. export

Input:

```json
{
  "document": "<Id Document>",
  "profile": "<Id ExportProfile>",
  "include_unaccepted": false,
  "timeout_ms": 10000 }
```

`include_unaccepted` is a boolean with default `false`. It is part of the schema, so a call that sets it to `true` is decoded
and then checked: without `export.unaccepted` the call is refused with `err:permission.denied` at decode step 8
(tool-generation.md §5), and nothing is compiled.

Composition: `cmd:export.compile` (EXP) for the profile, with `include_unaccepted` in its payload. EXP refuses the compile,
and does not filter, when an asset source is not `Accepted` and `include_unaccepted` is false: the result is
`err:export.unaccepted_source` before any encoder runs (compile-pipeline.md §4.1 step 2a, the acceptance gate; the field
is `ExportMeta.acceptance`). The export therefore succeeds only when every exported asset is accepted. Then
`cmd:export.write` writes the compiled package to the export directory of the profile. The host fills the `destination` of `cmd:export.write` (`ExportDestination::Directory`, holding the destination token that the host registers for the export directory of security.md F-1; tool-generation.md §3.3). The agent never supplies a destination, and the export tool has no destination argument. The registration of that token is PLAT's (DEF-PLAT-R11-863), and the source of the `written` list is EXP's (DEF-EXP-R11-862). The job of the compile step
(`JobKind::Compile`) is waited for up to `timeout_ms`.

Output schema (`ExportResult`):

| Field | Type | Presence |
|---|---|---|
| `status` | `"done"` or `"running"` | always |
| `job` | JobId text | when `status = "running"` |
| `manifest` | `ExportManifest` (EXP) | when `status = "done"` |
| `delivered` | `"file"` or `"download"` | when `status = "done"`; `"file"` when the host writes the files under the export directory (native host, or a paired browser whose `file` frames the host writes), `"download"` when no host is paired and the browser delivers them as downloads (hosting.md §4.5) |
| `written` | array of export-relative path strings | when `status = "done"`; the relative paths of the files the host wrote when `delivered = "file"`, and `[]` when `delivered = "download"`. The list is the one EXP defines for the result of `cmd:export.write` (DEF-EXP-R11-862); this tool does not derive it |

Paths in `written` are relative to the export directory (security.md F-2). Absolute paths and paths with `..` never appear.
Errors: EXP's `err:export.*` codes (including `err:export.unaccepted_source`); `err:permission.denied`; `err:agent.invalid_arguments`; the containment errors of security.md §5.

File writes go only to the export directory through the effect boundary (security.md §5). A browser host delivers the files
as `file` frames (hosting.md §4.5); then `delivered = "file"` and `written` lists the same relative paths.

### REQ-MCP-022 — Export writes only inside the export directory
- **Statement:** `export` never writes a file outside the export directory, `written` lists only export-relative paths, and a path in the request is never used as an output path (only the profile's configured directory is written).
- **Priority:** must

#### AC-MCP-022.1 — Path containment
- **Criterion:** For 500 generated profile and asset combinations with adversarial names (`..`, absolute paths, Windows drive letters, reserved device names), every `written` entry is a relative path whose canonical resolution lies under the export directory, and no request path is used. Zero escapes.
- **Verification:** unit (TEST-MCP-022)
- **Class:** exact

```formal
statement := all(C, mcp.export_case,
        holds(array.all(written(C), E => mcp.is_relative(E) and mcp.resolves_under(mcp.export_directory(C), E)))
        & holds(mcp.output_directory(C) == mcp.profile_directory(C))).
evidence := sampled(gen.ExportCase, 500).
```

Surfaces: MCP tool `export`; CLI `eidovra-headless export` and the pixel editor-equivalent options (cli.md §5).

## 13. Requirements

| Requirement | Subject |
|---|---|
| REQ-MCP-017 | The generic tool set is exactly the eleven names of §2 to §12 |
| REQ-MCP-018 | batch semantics (B-1 to B-6) |
| REQ-MCP-019 | dry_run |
| REQ-MCP-020 | txn_execute is atomic and flat |
| REQ-MCP-021 | compare_revisions bounds |
| REQ-MCP-022 | export containment |
| REQ-MCP-041 | render cache and eviction |
| REQ-MCP-043 | promotion target (agent-sessions.md §7.2) |

### REQ-MCP-017 — The generic tool set is fixed
- **Statement:** The server exposes exactly these generic tools: `txn_execute`, `batch`, `dry_run`, `query`, `subscribe`, `promote`, `render_preview`, `compare_revisions`, `simulate`, `validate`, `export`, and no other generic tool name.
- **Priority:** must

#### AC-MCP-017.1 — Fixed name set
- **Criterion:** The generic tool names reported by `tools/list` with a full-capability session equal the eleven names above, and no tool name outside generated names and this set is reported. Exact over 10 runs.
- **Verification:** mcp-contract (TEST-MCP-017)
- **Class:** exact

```test
kind := mcp_contract.
given := [full_capability_session, runs(10)].
do := [tools_list()].
expect := [same_set(generic_tool_names, ["txn_execute", "batch", "dry_run", "query", "subscribe", "promote", "render_preview", "compare_revisions", "simulate", "validate", "export"]), unlisted_names == 0].
```

## 14. Platform, security, limits

- Limits: `txn_execute` 4096 commands (the ARCH limit of one transaction); `batch` 256 items; `query` 64 queries; `compare_revisions` 1000 entries per page; `simulate` 100 000 steps; `render_preview` PNG of 4 194 304 bytes.
- Security: generic tools carry the capabilities of the tools they compose (G-3); `export` is the only generic tool with file writes and is governed by security.md §5.
- Platform: identical on all targets; only `subscribe` depends on the host's bus, which exists on every host.
