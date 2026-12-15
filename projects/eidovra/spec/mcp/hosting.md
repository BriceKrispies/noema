# MCP hosting: native, headless and browser pairing

Owner: MCP. Index: [index.md](index.md). Decisions: [ADR-0805](../decisions/ADR-0805.md) (the host is the
MCP server; browsers never serve MCP; pairing protocol), [ADR-0010](../decisions/ADR-0010.md).
Crates: `eidovra-mcp-host` (transports, pairing server, boundary), `eidovra-mcp-bridge` (browser side),
`eidovra-mcp` (model). Binaries: `eidovra-app-native`, `eidovra-app-web`, `eidovra-cli` (crate graph).

## 1. Who serves MCP

| Deployment | MCP server | Transports | State authority |
|---|---|---|---|
| Native desktop app (`eidovra-app-native`) | The app process, through `eidovra-mcp-host` | Streamable HTTP on loopback; stdio not offered by the app | The app's runtime |
| Headless CLI (`eidovra-headless`, built from `eidovra-cli`) | The CLI process | stdio (`mcp --stdio`) and Streamable HTTP on loopback (`mcp --http`) | The headless runtime |
| Browser application (`eidovra-app-web`) | The external `eidovra-host` process (a native build of `eidovra-mcp-host`) | Streamable HTTP and stdio of the host | The browser's runtime, reached through the pairing bridge |

The browser never listens, never spawns and never serves MCP. This follows from the browser sandbox
(§6) and ADR-0010. A browser project is served by the host only while a paired browser session is
connected; without the host, the browser app works fully for people (ADR-0010 consequence).

### 1.1 Routing of large transactions

The host counts the sub-commands `n` of the flat list of every `cmd:txn.apply` envelope before it submits the envelope
(the generated `txn_apply`, the generic `txn_execute`, and each `batch` item that is a transaction). The bound is
`UI_INLINE_TXN_COMMANDS_MAX` (100, performance/budgets.md; ADR-1063, ADR-1081).

| Serving host | `n` of 100 or fewer | `n` of 101 to 4096 |
|---|---|---|
| `eidovra-headless` | Applied in the runtime turn | Applied in the runtime turn; the headless runtime has no frame loop |
| Native app (`eidovra-app-native`) | Submitted to the runtime inbox and applied in its ordinary turn | Never submitted to the native frame loop. Submitted to the off-frame turn of architecture/runtime.md section 2.1 (the one native runtime driven without the viewport, the path measured by `WL-MCP` in AC-PERF-028.1), and the call waits for its outcome as for any command. The native app's frame loop observes only the resulting state change |
| Browser project served through the pairing bridge | Relayed as for any envelope (§4.4) | Relayed as for any envelope. AC-PERF-014.5 (c) names the native frame loop only, so the host adds no routing for the browser runtime |

The sentence that states this routing ends the `description` of `txn_apply` and `txn_execute` (tool-generation.md §7,
AC-MCP-015.2, AC-MCP-020.3). The mechanism by which the native app drives its runtime outside the frame loop is the off-frame turn of
architecture/runtime.md section 2.1 (rules O1 to O6, REQ-ARCH-170). The native row of the routing table means that off-frame
turn of the one native `Runtime`: there is no second runtime and no job (runtime.md O6, O7). MCP's obligation is the count, the
routing decision and the sentence.

## 2. Streamable HTTP (native app and headless)

### 2.1 Endpoint

| Item | Rule |
|---|---|
| Path | `/mcp`, single endpoint for POST and GET (2025-11-25 transports) |
| Bind | `127.0.0.1` by default; port from configuration, `0` means an ephemeral port written to the discovery file (security.md §4.1). `::1` is allowed. Any other address is refused (security.md REQ-MCP-031). |
| Methods | POST for requests, notifications and responses (`202 Accepted` for notifications and responses); GET returns `text/event-stream` for server-initiated notifications or `405` when not offered. DELETE terminates the Mcp-Session-Id session. |
| Headers checked | In this order: `Origin` (403 when present and not allowlisted), `Authorization: Bearer` (401), `MCP-Protocol-Version` (400 when absent or not `2025-11-25`, protocol.md §1), `Accept` (must list `application/json` and `text/event-stream` for POST, else 406) |
| Protocol session | `Mcp-Session-Id` is issued at `initialize` and is a connection handle only. Agent sessions do not depend on it (agent-sessions.md §2.2). |
| Responses | `application/json` for single responses; `text/event-stream` when progress or notifications precede the response (protocol.md §7). SSE events carry no event ids (no resumability; re-issue on loss). |
| Keep-alive | An SSE comment line every 15 seconds on open streams. |

### 2.2 Stdio

- Newline-delimited JSON-RPC on stdin and stdout; messages contain no embedded newlines (2025-11-25 stdio rule).
- All diagnostics go to stderr. Nothing else is written to stdout; the host's logger is configured with the stderr sink at start, before any message is read.
- End of stdin closes the connection and waits for in-flight calls up to 5 seconds, then exits with code 0.

### 2.3 Shutdown

On `SIGINT`, `SIGTERM` or a console control event the host stops accepting connections, lets in-flight
calls finish up to 5 seconds, submits `agent.close { session, reason: host_shutdown }` as the `host` actor for every open session (agent-sessions.md §8, rule C-H),
flushes the store (ARCH quit rule, runtime §4), and exits. It does not exit while a store write is in
flight.

### REQ-MCP-033 — Streamable HTTP conforms to the 2025-11-25 transport rules
- **Statement:** The endpoint implements the methods, headers and status codes of §2.1 and the stdio rules of §2.2.
- **Priority:** must

#### AC-MCP-033.1 — Status code table
- **Criterion:** Over 300 generated requests covering methods (GET, POST, DELETE, PUT), headers and bodies, every response status equals the rule table of §2.1; no response is 500 for a request the table covers. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-033)
- **Class:** exact

```test
kind := mcp_contract.
given := [generated_requests(300, methods([GET, POST, DELETE, PUT]), headers, bodies)].
do := [send_each_request()].
expect := [status_equals_rule_table_2_1 == true, covered_500_responses == 0].
```

#### AC-MCP-033.2 — Stdout carries only messages
- **Criterion:** For a stdio session of 1000 calls with stderr logging enabled, every stdout line parses as one JSON-RPC message. Zero non-message lines.
- **Verification:** integration (TEST-MCP-033)
- **Class:** exact

```test
kind := integration.
given := [stdio_session(calls(1000)), stderr_logging_enabled].
do := [run_stdio_session()].
expect := [stdout_lines_parse_as_json_rpc_message == true, non_message_lines == 0].
```

## 3. Headless operation

`eidovra-headless` runs without any window, GPU context or display connection:

| Rule | Statement |
|---|---|
| H-1 | The binary links `eidovra-runtime`, `eidovra-jobs`, `eidovra-store-fs`, `eidovra-mcp-host` and the core crates. It does not link `eidovra-ui`, `eidovra-gpu`, `eidovra-platform-native` windowing code (crate graph §2.2). |
| H-2 | A headless render uses the canonical CPU renderer (`eidovra-render-core`); no GPU is needed (ADR-0004). |
| H-3 | Every command of the native app is available with the same arguments (cli.md §2). Commands that exist only for UI interaction are absent. |
| H-4 | `--batch` (and `-b`) is accepted and is the default mode; it is a compatibility spelling of the pixel editor's batch flag (cli.md §4). |
| H-5 | Exit codes follow cli.md §3. |

### REQ-MCP-034 — Headless mode never needs a display
- **Statement:** `eidovra-headless` completes every command, query, render, export and MCP session with the display environment variables removed and no GPU device present, with output identical to the native app's canonical output.
- **Priority:** must

#### AC-MCP-034.1 — Runs with no display
- **Criterion:** On a host with no display server and no GPU adapter, a scripted session of 200 calls (including 20 renders and 5 exports) completes with exit code 0, and the render PNG hashes equal the native app's canonical hashes for the same requests. Zero differences.
- **Verification:** golden-image (TEST-MCP-034)
- **Class:** exact

```test
kind := golden_image.
given := [scripted_session(calls(200), renders(20), exports(5)), display_environment_removed, no_gpu_adapter_present].
do := [run_headless_session()].
golden := native_canonical_hashes(same_requests).
tolerance := exact.
expect := [exit_code == 0, render_png_hash_differences == 0].
```

## 4. Browser pairing

### 4.1 Roles

- `eidovra-app-web` (browser) contains `eidovra-mcp-bridge`, a WebSocket client.
- `eidovra-host` (native process, built from `eidovra-mcp-host` with the pairing server enabled) listens on loopback and is the MCP server for agents.

### 4.2 Configuration

| Setting | Default | Meaning |
|---|---|---|
| `pairing.port` | 47321 | Loopback port of the pairing server; `0` allowed, written to the discovery file |
| `pairing.origins` | empty | Allowlist of browser origins (`https://host[:port]`, exact match; `http://localhost` only in development builds). Empty means no browser can pair. |
| `pairing.token_ttl` | 15 minutes | Lifetime of a pairing token |

### 4.3 Protocol

Pairing is a short exchange. Each frame is a JSON object with a `type` field, UTF-8, at most 4 MiB.

| Step | Direction | Message |
|---|---|---|
| 1. Discover | browser → host | `GET http://127.0.0.1:<port>/v1/hello` with `Origin` header; the host answers `{ "host_version", "protocol": 1, "paired": bool }` only to an allowlisted origin, else `403` |
| 2. Preflight | browser → host (automatic for cross-origin requests that need CORS) | `OPTIONS` answered with `Access-Control-Allow-Origin: <origin>` (exact echo, never `*`) and `Vary: Origin`, only for allowlisted origins; other origins get no CORS headers. No Private Network Access header is sent (§5) |
| 3. Connect | browser → host | `ws://127.0.0.1:<port>/v1/bridge`; the handshake `Origin` must be allowlisted, else the upgrade is refused with HTTP `403` and no WebSocket frame is ever sent (REQ-MCP-032) |
| 4. Pair | browser → host | `{ "type": "pair", "token": "ppt_...", "origin": "<origin>", "app_version": "..." }` |
| 5. Confirm | host → browser | `{ "type": "paired", "host_version", "protocol": 1, "projects": [ids] }`, or `{ "type": "refused", "reason": "token" \| "origin" \| "expired" \| "used" }` followed by close code `4403` |
| 6. Serve | host → browser | `{ "type": "call", "id": n, "envelope": CommandEnvelope } ` or `{ "type": "call", "id": n, "query": QueryRequest }` (commands.md §2 and queries.md JSON shapes) |
| 7. Answer | browser → host | `{ "type": "result", "id": n, "outcome": "ok" \| "err", "value": ... }` where `value` is the `CommandOutcome` or `QueryResult` JSON, or the `CommandError` / `QueryError` JSON |
| 8. Events | browser → host | `{ "type": "event", "event": DomainEvent }` for each applied top-level command (domain-events.md) |
| 9. File | browser → host | `{ "type": "file", "id": n, "path": "<relative>", "bytes_b64": "..." }` for export output (§4.5) |
| Heartbeat | both | `ping` every 15 seconds; no `pong` in 45 seconds closes the socket |

Pairing token: `ppt_` plus 52 Crockford base32 characters, 32 random bytes from the host's OS
entropy, shown once by the host (console or native app UI). The host stores the pairing token's SEC `TokenRecord`, keyed by the BLAKE3
derive-key digest of the 32 raw bytes under `eidovra.token.v1` (security.md §4.2). It is valid for
15 minutes and is consumed by the first successful `pair`.

The token is not in the URL. A URL carrying it would enter browser history, server logs and referrers;
the user types or pastes it into the page, and the page sends it only in step 4.

### 4.4 Relay semantics

| Rule | Statement |
|---|---|
| R-1 | The host forwards calls in the order they were accepted by the host's runtime queue; the browser applies them in receipt order (ADR-0102 on the browser side). |
| R-2 | The browser's runtime is the authority for browser-hosted projects. For such a project the host holds no `ProjectState`, applies no project command itself, and relays each envelope it is given. The host holds the `SessionState` of its agent sessions (agent-sessions.md §1). |
| R-3 | A call whose bridge is not connected fails with `err:agent.browser_not_connected` (`retryable = true`, protocol.md §6.3). The host does not queue the call. |
| R-4 | A call in flight when the bridge closes fails with `err:agent.browser_not_connected`. Its command may or may not have been applied. The client does not resubmit a state-changing call without a document precondition (agent-sessions.md §5.4), and it reads the head with `qry:branch.list` before any retry. |
| R-5 | At most one bridge is paired per host. A second `pair` while one is paired is refused with `reason = "used"`. |
| R-6 | Agent sessions are host-side. An agent session's branch exists in the browser project; the bridge carries the command envelopes of agent-sessions.md §5.1 unchanged (the branch binding travels with the actor), and the head read of §5.2 is a relayed `qry:branch.list`. |

### REQ-MCP-039 — Bridge loss and discovery file failures are reported, not hidden
- **Statement:** A bridge loss fails the calls that need it with `err:agent.browser_not_connected` and retains no queue, and the discovery file exists only while its host is running with a valid token.
- **Priority:** must

#### AC-MCP-039.1 — Bridge loss
- **Criterion:** In 200 trials in which the bridge closes at a random point of a browser-project call sequence of 10 calls, every call sent after the close returns `err:agent.browser_not_connected` with `retryable = true`, no call is applied after the close, and the host queue of relayed calls is empty after the close. Zero violations.
- **Verification:** integration (TEST-MCP-039)
- **Class:** exact

```test
kind := integration.
given := [trials(200), browser_project_call_sequence(calls(10)), bridge_closes_at_random_point].
do := [run_call_sequence_with_bridge_close()].
expect := [refused_after_close == Err("agent.browser_not_connected"), refused_retryable == true, calls_applied_after_close == 0, relayed_queue_length_after_close == 0].
```

#### AC-MCP-039.2 — Discovery file lifecycle
- **Criterion:** Over 20 host starts and clean stops, the discovery file exists exactly while the host runs, its bearer token differs between two starts, and a file left by a killed host is refused by the next host's token check (401) for 100 of 100 requests. Zero violations.
- **Verification:** integration (TEST-MCP-039)
- **Class:** exact

```test
kind := integration.
given := [host_starts_and_clean_stops(20), leftover_discovery_file_from_killed_host, requests(100)].
do := [start_and_stop_host_each_time(), send_requests_with_leftover_token()].
expect := [discovery_file_exists_iff_host_running == true, bearer_token_differs_between_starts == true, leftover_token_refused_401_count == 100].
```

### 4.5 Files from the browser

Export output produced by the browser runtime is sent as `file` frames (step 9) and written by the
host under the export directory with F-2 to F-4 (security.md §5). Each file is at most 64 MiB. A browser
with no host paired delivers export output as a browser download instead; the MCP surface then
reports `written: []` and `delivered: "download"`.

### REQ-MCP-035 — Pairing grants nothing without origin and token
- **Statement:** A browser bridge reaches the host's runtime only after step 4 succeeds, which requires an allowlisted origin, the handshake origin equal to the pair frame origin, and an unused, unexpired token.
- **Priority:** must

#### AC-MCP-035.1 — Pairing gate (see also REQ-MCP-032)
- **Criterion:** Over 500 attempts with every combination of origin validity, token validity, token age and token reuse, exactly the all-valid attempts pair. An attempt with an unlisted handshake origin gets HTTP 403 and no upgrade (no frame). Every other invalid attempt upgrades, sends a `refused` frame with the right reason (`token`, `expired` or `used`; `origin` only for a `pair` frame whose origin differs from the handshake origin) and closes with `4403`. Zero violations.
- **Verification:** integration (TEST-MCP-035)
- **Class:** exact

```test
kind := integration.
given := [attempts(500, every_combination(origin_validity, token_validity, token_age, token_reuse))].
do := [submit_each_attempt()].
expect := [paired_attempts_iff_all_valid == true, unlisted_handshake_origin_http_status == 403, unlisted_handshake_upgrade_count == 0, other_invalid_upgraded == true, refused_reason_correct == true, refused_close_code == 4403].
```

### REQ-MCP-036 — CORS answers for allowlisted origins only
- **Statement:** The host answers a cross-origin preflight with an exact `Access-Control-Allow-Origin` echo only when the requesting origin is allowlisted, never with a wildcard, and it sends no Private Network Access header (§5).
- **Priority:** must

#### AC-MCP-036.1 — Preflight matrix
- **Criterion:** For 100 preflight requests with allowlisted, unlisted, `null` and wildcard-looking origins, the response carries an exact origin echo for allowlisted origins only, no response carries `Access-Control-Allow-Origin: *`, and no response carries `Access-Control-Allow-Private-Network`. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-036)
- **Class:** exact

```test
kind := mcp_contract.
given := [preflight_requests(100, origins([allowlisted, unlisted, null, wildcard_looking]))].
do := [send_each_preflight()].
expect := [exact_origin_echo_only_for_allowlisted == true, wildcard_allow_origin_responses == 0, private_network_header_responses == 0].
```

## 5. Local Network Access and browser rules

Research of 2026-12-07, with sources. It supersedes the Private Network Access header that ADR-0805 and earlier drafts
named (ADR-0813 records the correction). The header is not sent in this design.

- **Chrome** (primary page, read 2026-12-07): Chrome's Local Network Access page, https://developer.chrome.com/blog/local-network-access (published 2025-06-09, update note 2025-09-29). It states that Local Network Access "replaces that effort, after PNA was put on hold", which is the Private Network Access preflight approach, and it names no preflight response header. It says the prompt covers `fetch()`, subresource loading and subframe navigation to local and loopback addresses ("In Chrome 138" the check ran in opt-in blocking mode), that WebSocket, WebTransport and WebRTC connections "are not yet gated on the LNA permission", that Chrome planned to ship LNA for WebSockets in a later release without a stated version, and that "the Local Network Access permission prompt is launching in Chrome 142". It states that "the ability to request this permission is restricted to secure contexts", and that a private IP literal is exempt from mixed content (its example is a `fetch()` to a private IP literal).
- **Firefox** (primary page, read 2026-12-07): MDN, https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Local_network_access (last modified 2026-08-12). It names the permissions `local-network` (private addresses) and `loopback-network` (loopback addresses), lists WebSockets and WebTransport among the gated request types, and says that a request from a public origin to a loopback address shows a permission dialog. It names no Firefox version, does not say whether Firefox enables the prompt by default, and names no preflight header. The Firefox release that enables it is not confirmed from Mozilla release notes, so no Firefox version is stated.
- **Safari** (WebKit source, read 2026-12-07): WebKit pull request #76405, https://github.com/WebKit/WebKit/pull/76405 (opened 2026-10-09, last push 2026-10-23, open and labelled `merging-blocked` when read). It adds Local Network Access checks to WebSocket connections to local and loopback addresses and states that such connections "were never checked" before. The page does not say that the change has shipped in Safari, so no Safari release is stated. Safari's treatment of `ws://127.0.0.1` from an `https` page is therefore not confirmed.

Design consequence: the pairing gate is the allowlist and the token. The hello fetch of step 1 is the request the browser may gate, so a user who denies the permission sees the pairing fail with `err:agent.pairing_failed` and `reason = "network"`. A browser that does not gate WebSocket connects without a prompt, and the gate is unchanged. The Firefox and Safari behaviour is verified by the platform matrix (TEST-MCP-035 and TEST-MCP-036 in each supported browser), not assumed; the design does not depend on either outcome.

| Case | Design |
|---|---|
| Prompt shown for the hello fetch | The user grants it once; the bridge then connects |
| Prompt not shown (WebSocket not gated) | Pairing proceeds without a prompt; the origin allowlist and the token remain the gate |
| Future gating of WebSocket | The hello fetch of step 1 has already obtained the grant for the origin; the WebSocket follows |
| Browser refuses the request | The bridge reports `err:agent.pairing_failed` with `reason = "network"` to the app UI; the native host logs nothing secret |

A page on an `https` origin opening `ws://127.0.0.1` relies on loopback being treated as potentially trustworthy for
mixed content. The Chrome page above states the exemption only for permission-gated `fetch()` to a private IP literal; it
does not state it for WebSocket connections or for `127.0.0.1`. The platform test matrix (TEST-MCP-035 and TEST-MCP-036
in each supported browser) verifies this case instead of assuming it.

### 5.1 Error codes

| Code | Condition | Details keys |
|---|---|---|
| `err:agent.browser_not_connected` | No paired bridge for a browser-hosted project | `project` |
| `err:agent.pairing_failed` | Pairing refused or the network refused it | `reason` (`token`, `origin`, `expired`, `used`, `network`) |

## 6. Browser sandbox and process limitations

| Limitation | Consequence in this design |
|---|---|
| No listening sockets in the page | The page is always a client; the host is the server |
| No process spawning | The browser cannot run the host or any tool; the host is started by the user |
| No file access outside OPFS and user-chosen files | Export goes through downloads or the bridge `file` frames; project files live in OPFS (PER) |
| No shared memory across workers without isolation | Jobs use the worker pool with canonical bytes (ARCH ADR-0005) |
| Cross-origin requests gated by CORS and PNA | §4.3 step 2 |
| Background tabs throttle timers | Heartbeat and wake timers may be late; the core clamps backward clocks (ARCH runtime §5) |
| Tab close drops the socket | R-4: in-flight calls fail with `browser_not_connected` |

## 7. Platform considerations

- Windows: discovery file under the user's local application data directory with a current-user ACL; the host uses a named console control handler for shutdown.
- macOS and Linux: discovery file mode `0600`; SIGTERM handled.
- wasm32: no hosting code is compiled into `eidovra-app-web` except `eidovra-mcp-bridge`, the client side.
- The pinned WebSocket library in the host is `tungstenite` (crate graph §4); the bridge uses `web-sys` WebSocket.

## 8. Interaction behaviour

The host shows, in the native app and on the console, the list of connected agent sessions, the
paired browser origin, and the pairing token state (issued, used, expired). The native app's MCP panel
is `ui:panel.mcp_operations` (UI owns the panel; MCP specifies its content in §8 only). The panel reads the pairing state through
`qry:agent.bridge` and changes it only through the two commands below (ADR-0960: panels read through `qry:` and write
through `cmd:`). Neither is a tool that an agent session can see (tool-generation.md §8).

### type:BridgeState

- **Owner:** MCP

```rust
pub struct BridgeState {
    pub paired: bool,
    pub origin: Option<SmolStr>,           // the paired origin of §4.2 allowlist, when paired
    pub token_state: PairingTokenState,    // of the most recent pairing token
    pub expires_at: Option<Timestamp>,     // DATA; when token_state is Issued
}

pub enum PairingTokenState { None, Issued, Used, Expired }
```

### qry:agent.bridge — Browser pairing state (answered by the host)

- **Satisfies:** REQ-MCP-035, REQ-MCP-039
- **Gating:** REQ-MCP-035, REQ-MCP-039, REQ-MCP-049
- **Limits:** none
- **Parameters:** `{}`.
- **Result:** `type:BridgeState` (§8). Never includes a token or a digest.
- **Errors:** none beyond the envelope errors of ARCH.
- **Answered by:** the host, from its pairing state (not `AppState`); authorized as data with `host.user` (security.md §2.1, M-12).
- **Surfaces:** MCP tool `agent_bridge` (host-only, not listed for agents); UI `ui:panel.mcp_operations` (status); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(bridge.state(McpHost))` | `REQ-MCP-049`, `REQ-MCP-035` |

`bridge.state(H)` is the `BridgeState` of §8 read from the pairing state of host `H`. The row holds no token and no digest in the value.

### cmd:agent.pair_browser — Issue a pairing token for one origin

- **Satisfies:** REQ-MCP-032, REQ-MCP-035
- **Gating:** REQ-MCP-032, REQ-MCP-035, REQ-MCP-049
- **Effects:** none
- **Limits:** none
- **Payload:** `{ origin: SmolStr }`. The origin must be in the `pairing.origins` allowlist (§4.2).
- **Result:** `{ expires_at: Timestamp }`. The pairing token text is shown once by the host (console or native app UI) and is in neither the result, the state, the audit log nor a revision.
- **Errors:** `err:permission.origin_refused` (origin not allowlisted); `err:agent.pairing_failed` (details `reason = "used"`) while one bridge is already paired (R-5); `err:permission.denied` without `host.user`.
- **Undo:** None (host state).
- **Surfaces:** UI control "Pair browser" in `ui:panel.mcp_operations` (the control is enabled only for the `user` actor); MCP tool `agent_pair_browser` (host-only); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ has_host_user(Envelope)` | `err:permission.denied` | `REQ-MCP-032` |
| 2 | `\+ set.has(pairing_origins(McpHost), Origin)` | `err:permission.origin_refused` | `REQ-MCP-032` |
| 3 | `paired(McpHost)` | `err:agent.pairing_failed` | `REQ-MCP-035` |
| 4 | `true` | `ok(pairing.issued(McpHost, Origin), pairing.result(McpHost, Origin), [])` | `REQ-MCP-032`, `REQ-MCP-049` |

Helper atoms of the table. `has_host_user(E)` is true when the envelope actor of `E` holds the capability `host.user` (SEC §2.1). `pairing_origins(H)` is the `pairing.origins` allowlist of §4.2 of host `H`. `paired(H)` is true while one bridge is paired (R-5; the second `pair` is refused with `reason = "used"`). `pairing.issued(H, O)` is the host state with a new pairing token for origin `O` in the state `Issued`, the earlier token discarded. `pairing.result(H, O)` is the result `{ expires_at }`: the issue time plus `pairing.token_ttl` (§4.2). The token text is in none of the state, the result, the audit log or a revision. The authorization check (row 1) comes first, as for every command (the envelope is authorized before the command checks, REQ-ARCH-047), then the origin and the paired state.

### cmd:agent.unpair_browser — Revoke the paired bridge

- **Satisfies:** REQ-MCP-032, REQ-MCP-039
- **Gating:** REQ-MCP-032, REQ-MCP-039
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`.
- **Result:** `()`. Closes the bridge socket, discards the pairing token's SEC `TokenRecord` (security.md §4.2) and sets `paired = false`.
- **Errors:** `err:agent.browser_not_connected` when no bridge is paired; `err:permission.denied` without `host.user`.
- **Undo:** None (host state).
- **Surfaces:** UI control "Unpair" in `ui:panel.mcp_operations`; MCP tool `agent_unpair_browser` (host-only); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ has_host_user(Envelope)` | `err:permission.denied` | `REQ-MCP-032` |
| 2 | `\+ paired(McpHost)` | `err:agent.browser_not_connected` | `REQ-MCP-039` |
| 3 | `true` | `ok(bridge.unpaired(McpHost), none(), [])` | `REQ-MCP-032`, `REQ-MCP-039` |

`bridge.unpaired(H)` is the host state in which the bridge socket is closed, the `TokenRecord` of the pairing token is discarded (security.md §4.2) and `paired` is false. The helper atoms `has_host_user` and `paired` are those of `cmd:agent.pair_browser`. The authorization check (row 1) comes first, before the state check.

## 9. Testing

TEST-MCP-033 to TEST-MCP-036 in [tests.md](tests.md), and the cross-platform rows of verification
(`VER`).
