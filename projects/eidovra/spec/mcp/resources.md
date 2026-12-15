# Resource discovery and URIs

Owner: MCP. Index: [index.md](index.md). Binding background: data-model/identity.md (id text forms),
data-model/prefixes.md, ARCH queries.md, domain-events.md §2, protocol.md §4 and §9.

Resources let an agent address the things it reads without a tool call: a document, a revision, a
rendered preview, a job. A resource read is a query: it answers from the state value of one runtime
turn and changes nothing. Tools (generated or generic) are the only way to change state.

## 1. URI scheme

The scheme is `eidovra`. The URI authority is the resource kind. Every id segment is the id text form
of identifiers (`<prefix>_<26 Crockford base32>`, contracts §6.1), which contains only URI-safe
characters. A branch name segment is percent-encoded per RFC 3986 (branch names are PER's rules).

| Kind | URI template (RFC 6570) | Mutable | Content |
|---|---|---|---|
| Project | `eidovra://project/{project}` | yes | `qry:project.*` result |
| Document | `eidovra://document/{document}` | yes | `qry:document.*` summary: branch, head revision, dirty flag |
| Branch head | `eidovra://document/{document}/branch/{branch}` | yes (moves with commits) | head revision id and summary |
| Revision | `eidovra://document/{document}/revision/{revision}` | no | the revision record (PER) |
| Asset | `eidovra://asset/{document}/{asset}` | yes | `qry:asset.*` result (DATA), node tree summary |
| Sprite | `eidovra://sprite/{document}/{sprite}` | yes | `qry:sprite.*` result (PXL) |
| Render | `eidovra://render/{hash}` | no | the PNG for the request hash (REN, content addressed; the hash covers every input the render reads, §1.2) |
| Job | `eidovra://job/{job}` | yes until terminal | `JobRecord` (queries.md §2) |
| Validation | `eidovra://validate/{document}` | yes | `qry:validate.document` report |
| Diagnostics | `eidovra://diag/records{?since,limit}` | yes | `qry:diag.records` page |
| Agent session | `eidovra://agent/{session}` | yes | `qry:agent.session` result; readable only for the session itself or with `read.agent` |

`{hash}` is 64 lowercase hexadecimal characters (the `ContentHash` of the request). `{session}` is the
ActorId text (agent-sessions.md §2.1).

### 1.1 Parsing rules

| Rule | Statement |
|---|---|
| U-1 | A URI that does not match a template of §1 is `err:agent.bad_uri` (details `uri`). |
| U-2 | An id segment that fails the id text form is `err:agent.bad_uri`. |
| U-3 | A well-formed URI whose object does not exist is `-32002` (resource not found, the 2025-11-25 code) with `data.uri` set. A render whose output was evicted from the derived store is such an object (§1.2). |
| U-4 | Query parameters other than those listed in §1 are rejected with `err:agent.bad_uri`. Percent-decoding happens once; double-encoded segments are rejected. |
| U-5 | URIs are compared after the normalization of RFC 3986 §6.2.2 (case of the scheme and host, removal of default ports and dot segments). The kind segment is lowercase only. |

### 1.2 Render request hash

The request hash of `eidovra://render/{hash}` is REN's request hash: `blake3::hash` of the canonical encoding of
`type:RenderRequest` (rendering/pipeline.md section 2, ADR-0103). MCP defines no hash of its own. `cmd:render.canonical`
returns one such hash per requested frame in `type:CanonicalRenderPlan` (`hashes`, rendering/commands.md section 1), and
the generic tool `render_preview` reports the hash of its frame as `content_hash` (generic-tools.md §7). `RenderRequest`
carries every input the render reads (the source and art direction content hashes, the view, the overrides and the
frame), so an edit of any input gives a new hash and a cached output cannot be served for an out-of-date asset
(AC-MCP-041.2).

When the derived store has evicted an output, a read of its URI returns `-32002` with `data.uri` (U-3). It does not
re-render, because a read is a query and a render is a command (ADR-0812). The agent calls `render_preview` again for
the same binding, and the output is reproduced byte for byte (AC-MCP-041.3).

## 2. Discovery

A **head resource** is the head of the branch that the human actor `user` is bound to for one open document: the
`SessionState.branch_bindings` entry for `(user, document)` (rulings R4.2, agent-sessions.md §5.1). There is one head
resource per open document that has such a binding. The branch bound to the requesting session is never a head resource:
its head is part of the session's own agent resource. No checkout exists (rulings R4.2), so "checked-out" has no meaning here.

### REQ-MCP-023 — Discovery lists what is open and templates what is addressable
- **Statement:** `resources/list` returns the concrete resources that are open or current for the session: each open project, each open document, the head resource of each open document (§2), the session's own agent resource, and each job the session requested that is not terminal. `resources/templates/list` returns every template of §1 with its `name`, `description` and `mimeType`. Neither list enumerates revisions or renders, which are addressable by template only.
- **Priority:** must

#### AC-MCP-023.1 — Concrete list is exact
- **Criterion:** With two open projects, three open documents (each with a `(user, document)` branch binding, §2), two non-terminal jobs requested by the session, and the session open with its own agent branch, `resources/list` returns exactly 2 project, 3 document, 3 head, 2 job and 1 agent resources, in byte-sorted URI order, and no resource for the session's own branch head. Zero deviations over 20 states.
- **Verification:** mcp-contract (TEST-MCP-023)
- **Class:** exact

```test
kind := mcp_contract.
given := [two_open_projects, three_open_documents_with_user_bindings, two_non_terminal_jobs_requested_by_session, session_open_with_own_agent_branch, states(20)].
do := [resources_list()].
expect := [project_resources == 2, document_resources == 3, head_resources == 3, job_resources == 2, agent_resources == 1, byte_sorted_uri_order == true, session_branch_head_resources == 0].
```

#### AC-MCP-023.2 — Templates list is complete
- **Criterion:** `resources/templates/list` returns exactly the 11 templates of §1 in byte-sorted order of their `uriTemplate`. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-023)
- **Class:** exact

```test
kind := mcp_contract.
given := [templates_of_section_1].
do := [resources_templates_list()].
expect := [template_count == 11, sorted_by_uri_template_byte_order == true].
```

## 3. Reading

`resources/read` returns `contents` with one item: `mimeType` `application/json` and `text` the canonical JSON
of the query result, except `render` (`image/png`, `blob` base64) and `diag` (`application/json`).

The read is answered in one runtime turn (R5), so a read of a document and of its head branch in the
same batch agrees.

### REQ-MCP-024 — Read results equal the query result
- **Statement:** For every JSON resource, `JSON.parse(contents[0].text)` equals the result of the corresponding query on the same state value; for render resources the blob equals the PNG of REN for that hash.
- **Priority:** must

#### AC-MCP-024.1 — Read equals query
- **Criterion:** For 1000 generated states and every JSON resource kind of §1, the read result equals the query result (canonical JSON comparison). Zero differences.
- **Verification:** integration (TEST-MCP-024)
- **Class:** exact

```test
kind := integration.
given := [generated_states(1000), every_json_resource_kind_of_section_1].
do := [resources_read_and_matching_query_each()].
expect := [read_result_equals_query_result_canonical_json == true].
```

#### AC-MCP-024.2 — Malformed URIs are refused
- **Criterion:** For 1000 generated URIs that fail a rule U-1, U-2, U-4 or U-5 of §1.1 (a URI that matches no template, an id segment that fails the id text form, a query parameter outside §1, a double-encoded segment), each `resources/read` returns `err:agent.bad_uri` with details `uri` and reads no state; a URI that is well formed but names a missing object returns `-32002` instead (U-3). Zero deviations.
- **Verification:** integration (TEST-MCP-024)
- **Class:** exact

```test
kind := integration.
given := [generated_uris(1000, failing(U-1, U-2, U-4, U-5)), well_formed_uris_naming_missing_object].
do := [resources_read_each_uri()].
expect := [read_error == Err("agent.bad_uri"), error_details_uri == uri, state_reads == 0, missing_object_read_error_code == -32002].
```

## 4. Subscriptions

`resources/subscribe` and `resources/unsubscribe` (2025-11-25) and the `subscribe` generic tool
(generic-tools.md §8) register interest. A change to a subscribed URI sends
`notifications/resources/updated` with the URI.

| Kind | Fires when | Coalescing |
|---|---|---|
| Project, document, branch head | the head revision of the branch changes, or the open set changes | at most once per applied top-level command, after it is applied |
| Asset, sprite | a revision changes the object's content hash | at most once per applied top-level command |
| Job | the job's status or progress changes (`JobChanged` event) | at most one per 16 progress steps, and one per status change |
| Validation | the head of the document changes | at most once per applied top-level command |
| Diagnostics | a record is appended | at most one per runtime turn in which records were appended |
| Revision, render | never (immutable) | none |

The rule of the first three rows means a subscriber never sees an intermediate state of a transaction: a transaction
is one applied top-level command (transition.md §4.1). Job and diagnostics events are not commands, so their rules bound
their rates explicitly; AC-MCP-010.3 measures the job rule. A notification carries only the URI; the client reads the
resource for the current value, so coalesced notifications lose no final state.

## 5. Limits

| Quantity | Limit |
|---|---|
| Resource read result | 8 MiB (protocol.md §11) |
| Diagnostics page | 1024 records (ARCH diag.records) |
| Concrete resources per list | 100 per page (protocol.md §4) |
| Subscriptions per session | 256 (protocol.md §11) |

## 6. Security

Reading a resource requires the same capability as the query it wraps (security.md §2). The
`agent` resource of another session is returned only with the capability `read.agent`; it never
includes the token or the token hash, only the ActorId, label, capabilities, branch and counters.

## 7. Tests

TEST-MCP-023 and TEST-MCP-024 in [tests.md](tests.md).
