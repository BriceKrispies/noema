# Localhost server hardening, tokens, actors and replay protection

Owner: SEC. Index: [index.md](index.md). Wire formats, frame shapes and the pairing state machine's messages are owned by
MCP ([hosting.md](../mcp/hosting.md) §4, [security.md](../mcp/security.md) §4). This file owns the security properties
those formats must have, the data the host keeps about tokens, actors and origins, and the rules the host edge applies.
Decisions: [ADR-1003](../decisions/ADR-1003.md) (edge rules and replay), [ADR-1005](../decisions/ADR-1005.md) (accepted
residual risks), [ADR-1010](../decisions/ADR-1010.md) (CLI credential), [ADR-1012](../decisions/ADR-1012.md) (connection
actors), [ADR-1014](../decisions/ADR-1014.md) (token model).

## 1. Threats addressed

| Threat | Source | Addressed by |
|---|---|---|
| DNS rebinding: a web page on a hostile domain resolves to 127.0.0.1 and talks to the host | Browser page | Host header allowlist (§3.2), Origin allowlist (§3.3) |
| Cross-origin page sends a simple request (form POST, `text/plain` body) to the host | Browser page | JSON-only content type (§3.5), no CORS wildcard (§3.4) |
| Browser page pairs with the host without the user | Browser page | One-shot token shown to the user, origin bound at pairing (§2.2, §4) |
| Attacker replays an old pairing frame or bridge frame | Local process on the loopback path | Token consumed on first use; per-bridge sequence numbers (§4.3) |
| Host reachable from the network | Remote host | Loopback-only bind (§5) |
| Token read from logs, the project file or a crash report | Local | Only hashes are kept (§2.1); INV-SEC-004 |
| A run of the CLI claims a human identity it does not have | Same-user process | CLI credential and actor restriction (§2.4, ADR-1010) |
| A slow or silent client holds a connection slot | Local or browser | Edge deadlines (§6) |

## 2. Tokens and actors

The host edge, the token table, the bridge and the CLI credential file are trusted runtime (ADR-0015); the rules of this
section bind that runtime whatever code implements it.

### 2.1 Data

### type:TokenKind

- **Owner:** SEC

```rust
pub enum TokenKind {
    Pairing,     // one-shot, given to the browser through the pair frame (ppt_ text)
    Agent,       // one agent session, HTTP bearer (ags_ text, agent-sessions.md §2.2; ADR-0815 decision 1)
    Discovery,   // the bearer token of the discovery file, for the bootstrap connection (mct_ text, MCP security.md §4.2)
    Cli,         // the CLI credential of cli.key, Human trust only when verified (ccr_ text)
}
```

### type:TokenExpiry

- **Owner:** SEC

```rust
pub enum TokenExpiry {
    Pairing { deadline_mono_ms: u64 },                         // issued + pairing_ttl_ms
    Agent { idle_ms: u64, last_used_mono_ms: u64 },            // idle expiry (T6)
    UntilHostStop,                                              // Discovery and Cli
}
```

### type:TokenRecord

- **Owner:** SEC

```rust
/// The host keeps one record per token. The token text is never stored. The table is keyed by `hash`.
pub struct TokenRecord {
    pub kind: TokenKind,
    pub hash: [u8; 32],                        // blake3::derive_key("eidovra.token.v1", the 32 raw token bytes) (rulings-r1 R3.1)
    pub actor: ActorId,                        // Pairing: "bridge"; Agent: the session's actor; Discovery: "bootstrap"; Cli: "cli"
    pub issued_mono_ms: u64,                   // monotonic reading at issue (expiry clock, §2.3)
    pub issued_at_ms: i64,                     // boundary wall clock at issue (metadata only, contracts §8)
    pub expiry: TokenExpiry,
    pub consumed: bool,                        // Pairing: true after the first successful pair
    pub bound_origin: Option<Origin>,          // Pairing: set at successful pair
    pub project: Option<Id<Project>>,          // Pairing: the project the bridge is granted on (§4.2)
}
```

Token material: 32 bytes from the operating system random source at the boundary (contracts §12; OS entropy enters the
core only as data). The text is shown once, except the Discovery and Cli texts, which are written to their private files
(§2.4 and audit-and-secrets.md §1). The host writes no plaintext token to any other file.

### 2.2 Issue and use

| Rule | Statement |
|---|---|
| T1 | A token is 256 bits of OS randomness. A token generator that produces fewer than 256 bits fails the build (TEST-SEC-013). |
| T2 | Lookup computes `blake3::derive_key("eidovra.token.v1", presented bytes)` and looks the digest up in the token table (an ordered map keyed by `hash`). The key is a hash of a 256-bit random value, so the lookup reveals nothing about the token, and no constant-time comparison is required. Every token kind uses this one derive-key context (contracts §17 rule 2). |
| T3 | A pairing token is valid while `now_mono < deadline_mono_ms` and `consumed == false`. Setting `consumed = true` and `bound_origin` is one atomic compare-and-set under the boundary's token-table lock. |
| T4 | Checks for a pair frame run in this order and stop at the first failure: (1) no record for the hash: `err:permission.token_invalid`; (2) the origin of the handshake differs from the frame's origin, or is not allowlisted: `err:permission.origin_refused`; (3) expired: `err:permission.token_expired`; (4) consumed: `err:permission.token_used`. Refusals (1) to (3) change no state. A refusal (4) changes no state. |
| T5 | `pairing_ttl_ms` is in `60_000 ..= 900_000`; the default is `900_000` (MCP hosting §4.2). A configured value outside that range is refused at start. |
| T6 | An agent token is rotated at every host start and expires at the first of: `agent.close` (the record is removed), host stop, or `AGENT_TOKEN_IDLE_MS` = 1,800,000 ms without an authenticated request. Each authenticated request sets `last_used_mono_ms`. |
| T7 | Carriage. Discovery, Agent and Cli tokens travel only in the `Authorization: Bearer` header of an HTTP request. Pairing tokens travel only in the body of the `pair` frame. A token found anywhere else (URL, query string, cookie, tool argument, other frame or body) is ignored, and the request is answered as if it carried no token. A protected request without a valid header gets 401 with `err:permission.token_invalid`. The stdio transport has no header and carries no token; its binding is rule T10. |
| T8 | One actor per request. A request carries at most one `Authorization` header; two headers are refused with 401. The token resolves to one `TokenRecord`, and that record's `actor` is the request's actor. |
| T9 | The Discovery token is written to the discovery file (MCP §4.1). Its actor is `bootstrap`, which may only issue `cmd:agent.open` under rule G8b (grants.md §2). |
| T10 | Stdio binding (ADR-0815 decision 2). A stdio connection has no header and no token, so its actor is set by the connection and not by a carried token. Until the connection's own `agent.open` succeeds, the connection holds the bootstrap actor's authority and nothing else (capabilities.md §3.1). That `agent.open` binds the connection to the session it opened, and the connection then holds the session's actor, which is the `actor` of the session's `Agent` `TokenRecord` (§2.1), and the session's grants. A bound connection is bound to at most one session and cannot issue `agent.open` again (ADR-1019 rule 1). The binding is host connection state outside `AppState`, is never persisted and is never shared between connections. When the session closes or the connection ends, the binding is removed and the connection holds no authority; it is never returned to the bootstrap actor. |

### 2.3 Expiry clock

Expiry uses the boundary's monotonic clock: `Instant` elapsed since host start, in milliseconds (`now_mono_ms`).
Wall-clock time is metadata only and is never compared with an expiry. A pairing token is expired when
`now_mono_ms >= deadline_mono_ms`; an agent token is expired when `now_mono_ms - last_used_mono_ms >= idle_ms`. A
backward step of the wall clock therefore changes no expiry. A host on a platform without a monotonic clock does not
start (the native platforms of PLAT all provide one). The core receives `now` only as an explicit input of a pairing
command, as contracts §8 requires, and the clock kind is recorded in `PairingPaired` (audit-and-secrets.md §2.1).

### 2.4 CLI credential

| Rule | Statement |
|---|---|
| K1 | At start the host creates `cli.key`, a file in the user's private data directory under rule S3, holding one `ccr_` text (`ccr_` plus 52 Crockford base32 characters, 256 bits). It is rotated at each start and deleted at clean shutdown. |
| K2 | The host stores the credential's `TokenRecord` (kind `Cli`, actor `cli`, expiry `UntilHostStop`). The text is never stored. |
| K3 | A CLI run presents the credential in the `Authorization: Bearer` header of its requests to the boundary, read from the file or from the environment variable `EIDOVRA_CLI_CREDENTIAL` (S4). It is never a command-line argument. A run with a valid credential has actor `cli` and Human trust. A run without one has actor `cli-unauthenticated` and no authority (ADR-1010). A remote SDK client is an agent session (ADR-0817) and never presents the CLI credential; the in-process SDK client has no connection and no credential (capabilities.md §3.1). Human trust never comes from the presence of a file or a name alone. |
| K4 | A run that presents a wrong credential is refused with `err:permission.token_invalid` and does not fall back to `cli-unauthenticated`. |
| K5 | The host never sends the credential to an agent session, and the MCP host never discloses files. The residual risk of a same-user process that runs commands is recorded in threat-model.md §5. |

## 3. Edge policy

### 3.1 Data

### type:Origin

- **Owner:** SEC

```rust
/// Exact text: scheme, lowercase host, optional port, no path, no userinfo, no trailing slash.
pub struct Origin(SmolStr);
```

### type:HostHeader

- **Owner:** SEC

```rust
/// Host header text, lowercase, "<host>:<port>" or "[::1]:<port>".
pub struct HostHeader(SmolStr);
```

### type:SocketAddr

- **Owner:** SEC

The address `std::net::SocketAddr` the edge listens on: a loopback address and a port. The address is the 16 bytes of an IPv6 address, an IPv4
address in its IPv4-mapped form (`::ffff:a.b.c.d`), so that one value stands for both families.

```rust
pub struct SocketAddr { pub ip: [u8; 16], pub port: u16 }
```

### type:EdgePolicy

- **Owner:** SEC

```rust
pub struct EdgePolicy {
    pub listen: std::net::SocketAddr,          // loopback only (§5); its port is the `pairing.port` preference
    pub allowed_hosts: OrdSet<HostHeader>,     // derived: {"127.0.0.1:P", "localhost:P", "[::1]:P"}, P = listen port
    pub allowed_origins: OrdSet<Origin>,       // the `pairing.origins` preference plus the derived self origin (§3.1); the self origin is never removed
    pub pairing_ttl_ms: u64,                   // the `pairing.token_ttl_ms` preference; 60_000 ..= 900_000
    pub max_body_bytes: u32,                   // 4_194_304 (4 MiB, MCP frame limit)
    pub max_in_flight: u32,                    // 8 per connection (MCP limit)
    pub max_connections: u32,                  // 64 (MCP session limit)
    pub header_read_ms: u32,                   // §6
    pub body_read_ms: u32,                     // §6
    pub unpaired_idle_ms: u32,                 // §6
}
```

`Origin` validation: scheme `https` (any host), or `http` only for `localhost` and `127.0.0.1` in development builds
(compile-time feature `dev-origins`). Release builds refuse every other `http` origin with `err:permission.origin_refused`.
`null`, origins with a path, userinfo or a trailing slash are refused at configuration.

**Self origin (the browser page).** The browser page is served by the host itself (supply-chain-and-wasm.md §3). Its origin
is the *self origin* `http://127.0.0.1:<P>`, where `P` is the port of the listener bound at start, after rule B3. The host
derives the self origin, adds it to `allowed_origins` and to the Host allowlist of §3.2, and no preference or pairing
token can remove or replace it. It is accepted in release builds as the one `http` origin, and only when the request's
`Host` is `127.0.0.1:<P>`. It is never `localhost` or `[::1]`, and the `pairing.origins` preference cannot list it. The
DNS-rebinding rule of §3.2 still applies, so a page on another domain that resolves to `127.0.0.1` keeps its own `Host`
and is refused. A pairing from the self origin still needs the one-shot token of T3 and the origin equality of §4.1.

### 3.2 Host header rule (DNS rebinding)

For every HTTP request and every WebSocket upgrade:

1. Read the `Host` header. Missing → `400 Bad Request` (HTTP/1.1 requires it).
2. Lowercase it. If it is not in `allowed_hosts`, answer `403` with `err:permission.host_refused`. Nothing else is read
   from the request.

A rebinding page keeps its own domain in `Host`, so it fails here even after its DNS name resolves to 127.0.0.1.

### 3.3 Origin header rule

1. If the `Origin` header is present and not in `allowed_origins` (exact match, case-folded scheme and host), answer
   `403` with `err:permission.origin_refused` and `origin_present = true`. `null` is never in the allowlist.
2. If `Origin` is absent, the request is from a non-browser client. It is accepted only with a valid bearer token (T7).
   A request without `Origin` and without a valid token gets `401`.
3. The WebSocket handshake `Origin` must be in the allowlist, and must equal the `origin` field of the `pair` frame
   (MCP hosting §4.3 step 4), else the upgrade is refused with `403`.

### 3.4 Response headers

| Header | Rule |
|---|---|
| `Access-Control-Allow-Origin` | Echo the request origin exactly, only when it is in `allowed_origins`; otherwise absent. Never `*`. |
| `Access-Control-Allow-Private-Network` | `true` only on preflights from allowlisted origins (MCP REQ-MCP-036). |
| `Vary` | `Origin` on every response that depends on it. |
| `Access-Control-Allow-Credentials` | Never sent. The host sets no cookies. |
| `Set-Cookie` | Never sent. |
| `Content-Security-Policy` | Not applicable to the JSON API; the browser bootstrap page carries the CSP of [supply-chain-and-wasm.md](supply-chain-and-wasm.md) §3. |

### 3.5 Request body rule

A request with a body must have `Content-Type: application/json` (parameters such as `charset=utf-8` allowed). Any other
type is answered `415` with `err:permission.content_type_refused`. The browser's cross-site "simple request" content
types (`text/plain`, `application/x-www-form-urlencoded`, `multipart/form-data`) therefore never reach the decoder
and never trigger a preflight bypass.

### 3.6 Methods and redirects

Only the methods of the MCP endpoint (`POST`, `GET`, `DELETE`) and the pairing paths of MCP §4.3 are served. Any other
method is `405`. The host never issues a redirect.

## 4. Pairing and bridge state

### 4.1 State machine

```text
Unpaired --(pair frame: token valid, unconsumed, unexpired; origin == handshake origin, allowlisted)--> Paired(bridge)
Paired(bridge) --(close, ping timeout 45 s, or bridge error)--> Unpaired  (token stays consumed; bridge grants are revoked)
Unpaired --(any other frame, or failed pair)--> Closed(4403)
```

- A failed pair closes the socket with code `4403` after a `refused` frame (MCP §4.3 step 5). The token is not consumed
  by a failed check (T4 refusals (1) to (3)), and is consumed by a successful pair only.
- A second bridge while one is `Paired` is refused with `reason = "used"` (MCP R-5).
- After a bridge closes, a new bridge needs a new pairing token. Reconnection never reuses a consumed token (T3).

### 4.2 Bridge state and actor

The host records one `BridgeState` for the paired bridge:

```rust
pub struct BridgeState {
    pub origin: Origin,                 // fixed for the life of the bridge (the token's bound_origin)
    pub actor: ActorId,                 // always "bridge" (capabilities.md §3.1)
    pub project: Id<Project>,           // chosen by the user when the pairing token was issued
    pub connected_at: Timestamp,        // boundary wall clock (metadata; PairingStatus carries the same value)
    pub last_seq: u64,
}
```

### type:PairingStatus

- **Owner:** SEC

```rust
/// The pairing and bridge state the boundary-status channel shows (runtime.md `HostSnapshot.pairing`, ADR-0144).
/// Plain data in the crate `eidovra-ui-model`, which holds it for placement only (ADR-0144 point 1): its field types are
/// `u64`, `Timestamp` (`eidovra-base`), `SmolStr` and `Vec`, and it names no `eidovra-security` type, so
/// `eidovra-ui-model` compiles it without `eidovra-security`. It carries no token text, no token digest and no secret:
/// only the state, the bound origin text and the deadline.
pub struct PairingStatus {
    pub bridge: BridgeLink,
    pub token: PairingTokenStatus,
}

pub enum BridgeLink {
    Unpaired,
    Paired { origin: SmolStr, connected_at: Timestamp },   // origin: the exact Origin text of §3.1 (SmolStr, not the SEC type Origin); connected_at: the connection time of the bridge's BridgeState (§4.2), same type
}

pub enum PairingTokenStatus {
    None,                                              // no pairing token issued since start
    Issued { deadline_mono_ms: u64 },                  // T3: valid while now_mono_ms < deadline_mono_ms and not consumed
    Used,                                              // consumed by a successful pair (T3)
    Expired,                                           // deadline passed without a pair (T3)
}
```

The host derives `PairingStatus` from its pairing state and `BridgeState` on each change, and the runtime copies it into
`HostSnapshot` for each frame. The values are host state: they are never persisted, never part of `AppState`, and never
a query result of `AppState`.

At a successful pair the host creates the grant `GrantSource::Profile { profile: "bridge", granted_by: "user" }` for
`bridge` at `GrantScope::Project(project)`, using the `bridge` profile of capabilities.md §9. When the bridge closes,
the host revokes every grant of `bridge` (the same rule as G7 for agents). Every frame of the bridge is authorized as
an envelope of actor `bridge`. The bridge never acts as `user` and holds no `host.*` capability.

### 4.3 Replay protection

| Rule | Statement |
|---|---|
| R1 | Every frame from the browser after pairing carries `seq: u64`, starting at 1 for the first frame after `paired`, incremented by exactly 1 per frame. (The `seq` field is required of MCP's frame format; MCP owns the field name in its wire spec, see `_interfaces.md`.) |
| R2 | A frame with `seq <= last_seq` is refused with `err:permission.replay_detected` (`last_seq`, `given_seq`) and does not run. A frame with `seq > last_seq + 1` closes the bridge with `4400` (a gap means loss or injection). |
| R3 | `last_seq` advances only for accepted frames. |
| R4 | A `result` frame whose `id` does not match an in-flight call of the host is refused and does not advance `last_seq`. |
| R5 | Call ids from the host are unique per bridge (monotonic counter). The host never reuses an id after a bridge closes (new bridge, new counter space; the bridge's own id is part of the stored state). |

The sequence rule is a replay guard within one connection. Across connections, the one-shot token (T3) is the guard. The
loopback connection is not encrypted; the residual risk is in [audit-and-secrets.md](audit-and-secrets.md) §5 and ADR-1005.

## 5. Bind address

| Rule | Statement |
|---|---|
| B1 | The listen address must be `127.0.0.1` or `::1` (or any address in `127.0.0.0/8`). |
| B2 | `0.0.0.0`, `::`, any private or public address and any hostname are refused at configuration with `err:permission.bind_refused` (`address_class`); the process exits with code 6 (MCP cli.md §3). |
| B3 | A port of `0` is allowed; the bound port is written to the discovery file and into `allowed_hosts` before the first request is served. |

## 6. Limits and edge deadlines

Edge deadlines are boundary policy. They are not core limits and they are not durations in the core (resource-limits.md
§1 principle 1 covers the core only). Each deadline frees a connection slot.

| Limit | Value | Enforced at |
|---|---|---|
| HTTP header section | 16 KiB | before parsing the body |
| Header read deadline (`header_read_ms`) | 10,000 ms from the first byte of a request | the HTTP reader; the connection is closed without a response |
| Request body read deadline (`body_read_ms`) | 30,000 ms from the end of the headers | the HTTP reader; the connection is closed with `408` |
| Request body | 4 MiB (`max_body_bytes`) | §3.5, before JSON decoding. A body above it, by `Content-Length` or by bytes read, is refused with status 413, no body and no error code, the connection is closed, and the decoder is not called (resource-limits.md §5, `HTTP_BODY_BYTES_MAX`; DEF-SEC-R11-506) |
| Pairing or bridge frame | 4 MiB | frame reader |
| Unpaired idle (`unpaired_idle_ms`) | 60,000 ms without a byte on a connection that has not paired | the accept loop; closed without a response |
| Connections | 64 | accept loop; the 65th is closed with `503` |
| In-flight calls per connection | 8 | dispatcher |
| Keep-alive ping | 15 s; no pong in 45 s closes | bridge |

## 7. Requirements

INV-SEC-004 and INV-SEC-005 are defined in [index.md](index.md) §12.

### REQ-SEC-010 — Loopback-only listener
- **Statement:** The host's HTTP and WebSocket listener binds only to a loopback address, and any other configured address is refused before the listener opens.
- **Priority:** must

#### AC-SEC-010.1 — Address matrix
- **Criterion:** For 200 configured addresses (loopback IPv4 and IPv6, unspecified, private, public, hostnames, IPv4-mapped IPv6 of each), exactly the loopback addresses open a listener; every other address exits with code 6 and `err:permission.bind_refused`; a listener on any other address is never created (checked with a socket table snapshot). Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Addresses(200, [loopback_ipv4, loopback_ipv6, unspecified, private, public, hostname, ipv4_mapped_ipv6_of_each])].
do := [start_host, snapshot_sockets].
expect := [addresses_with_listener == loopback_addresses, array.all(exit_codes_of_other_addresses, Same(6)), array.all(codes_of_other_addresses, Same(Err("permission.bind_refused"))), listeners_on_other_addresses == []].
```

### REQ-SEC-011 — Host and Origin allowlists
- **Statement:** The host edge refuses every request whose `Host` is not in `allowed_hosts`, and every request whose `Origin` is present and not in `allowed_origins`, before any MCP or pairing logic runs.
- **Priority:** must

#### AC-SEC-011.1 — Rebinding and origin matrix
- **Criterion:** For 2,000 generated requests with varied `Host` (allowlisted, rebinding domain, trailing dot, mixed case, missing, IP form) and `Origin` (absent, allowlisted, unlisted, `null`, mixed case, trailing slash) values, the response code equals the table of §3.2 and §3.3 in every case; a refused request reaches no handler (counting wrapper). Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Requests(2000, Hosts([allowlisted, rebinding_domain, trailing_dot, mixed_case, missing, ip_form]), Origins([absent, allowlisted, unlisted, null, mixed_case, trailing_slash])), CountingWrapper(handler)].
do := [send_each].
expect := [array.len(response_codes) == 2000, response_codes == codes_of_sections_3_2_and_3_3, handler_calls_of_refused_requests == 0].
```

#### AC-SEC-011.2 — No wildcard CORS
- **Criterion:** For 500 responses over all request kinds, no response carries `Access-Control-Allow-Origin: *`, and every `Access-Control-Allow-Origin` value equals the request's `Origin` and is in `allowed_origins`. Zero violations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Responses(500, AllRequestKinds())].
do := [collect_each].
expect := [wildcard_allow_origin_headers == 0, allow_origin_values == request_origins_of_responses_with_allow_origin, array.all(allow_origin_values, MemberOf(allowed_origins))].
```

#### AC-SEC-011.3 — Self origin only
- **Criterion:** In a release build with the listener bound to port `P` (any `P` from 1 to 65535, including a port 0 bound to `P`), the origins `http://127.0.0.1:P` with `Host` `127.0.0.1:P` are accepted for the page and the WebSocket upgrade in 100 of 100 cases. The origins `http://localhost:P`, `http://[::1]:P`, `http://127.0.0.1:Q` for `Q` ≠ `P`, `https://` origins not listed in `pairing.origins`, and `http://127.0.0.1:P` with a `Host` other than `127.0.0.1:P` are refused with `err:permission.origin_refused` or `err:permission.host_refused` in 400 of 400 cases. No preference value removes the self origin from `allowed_origins` in 100 of 100 configurations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [ReleaseBuild(), Listener(Port("P"), 1, 65535, IncludingPort0BoundTo("P")), SelfRequests(100, "http://127.0.0.1:P", "127.0.0.1:P", [page, websocket_upgrade]), OtherRequests(400, [Origin("http://localhost:P"), Origin("http://[::1]:P"), OriginOfOtherPort("http://127.0.0.1:Q", "Q", "P"), OriginNotInPairingOrigins("https://unlisted.example"), OriginWithOtherHost("http://127.0.0.1:P", "127.0.0.1:P")]), Preferences(100)].
do := [send_each, apply_each].
expect := [array.len(accepted_self_requests) == 100, array.len(refused_other_requests) == 400, array.all(codes_of_other_requests, OneOf([Err("permission.origin_refused"), Err("permission.host_refused")])), array.len(self_origin_in_allowed_origins) == 100, array.all(self_origin_in_allowed_origins, Same(true))].
```

### REQ-SEC-012 — Content type and method restriction
- **Statement:** A body-carrying request with any content type other than `application/json` is refused with `415` before decoding, and methods outside §3.6 are refused with `405`.
- **Priority:** must

#### AC-SEC-012.1 — Simple-request types refused
- **Criterion:** For 500 requests (each of the 5 cases `text/plain`, `application/x-www-form-urlencoded`, `multipart/form-data`, `application/octet-stream` and missing, times 100 bodies), every one returns `415` and the decoder is not called (counting wrapper). Zero exceptions.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, "request"), fixture("content_types", ["text/plain", "application/x-www-form-urlencoded", "multipart/form-data", "application/octet-stream", "missing"]), fixture("bodies_per_content_type", 100), fixture("decoder", "counting_wrapper")].
do := [each_request_sent].
expect := [responses_with_status_415 == 500, decoder_calls == 0].
```

### REQ-SEC-013 — Tokens are 256-bit, hashed, carried in one place and expired by the monotonic clock
- **Statement:** Every token is 32 bytes of OS randomness, stored only as its BLAKE3 hash, looked up by that hash (T2), carried only where T7 allows, consumed or expired per T3, T4 and T6, and never accepted from any other carriage.
- **Priority:** must

#### AC-SEC-013.1 — Entropy and storage
- **Criterion:** For 10,000 generated tokens, each has 32 bytes, all 10,000 are distinct, and the chi-square test of byte frequencies over the 10,000 × 32 bytes stays below the 0.1 % critical value for 255 degrees of freedom; no stored record contains the token's text or its raw bytes (checked by scanning the record's serialized form). Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, token,
        holds(array.len(token.bytes(T)) == 32
              and (\+ bytes.contains(serialized(token.record(T)), token.text(T)))
              and (\+ bytes.contains(serialized(token.record(T)), token.bytes(T)))))
    & all(Ts, array(token),
        holds(array.len(token.distinct(Ts)) == 10000)
        & holds(stats.chi_square(token.byte_counts(Ts)) < stats.chi_square_critical(255, 0.001))).
evidence := [sampled(gen.Token, 10000), sampled(gen.TokenBatch(10000), 1)].
```

#### AC-SEC-013.2 — Pairing lifecycle
- **Criterion:** For 500 pairing attempts over every combination of (token valid, expired, consumed, unknown) × (origin valid, mismatched), exactly the (valid, valid) attempts pair and each other attempt returns the code of T4 in the order (1) to (4); a second pair with a consumed token is refused in 100 of 100 cases. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [PairingAttempts(500, ["valid", "expired", "consumed", "unknown"], ["valid", "mismatched"]), SecondPairs(100, WithConsumedToken())].
do := [send_each].
expect := [paired_combinations == [Combination("valid", "valid")], outcomes_by_combination == [Outcome("unknown", "valid", Err("permission.token_invalid")), Outcome("unknown", "mismatched", Err("permission.token_invalid")), Outcome("valid", "mismatched", Err("permission.origin_refused")), Outcome("expired", "mismatched", Err("permission.origin_refused")), Outcome("consumed", "mismatched", Err("permission.origin_refused")), Outcome("expired", "valid", Err("permission.token_expired")), Outcome("consumed", "valid", Err("permission.token_used"))], array.len(refused_second_pairs) == 100].
```

#### AC-SEC-013.3 — Carriage
- **Criterion:** For 500 requests that carry a valid agent token in a URL, a query string, a cookie, a tool argument or a frame body and no `Authorization` header, every request is refused with 401 and the decoder of the protected endpoint is not called (counting wrapper); 500 of 500 cases. Requests with two `Authorization` headers are refused with 401 in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Requests(500, ValidAgentTokenIn(["url", "query_string", "cookie", "tool_argument", "frame_body"]), WithoutHeader("Authorization")), Requests(100, WithHeaders("Authorization", 2)), CountingWrapper(protected_endpoint_decoder)].
do := [send_each].
expect := [array.len(status_codes_of_token_requests) == 500, array.all(status_codes_of_token_requests, Same(401)), decoder_calls_of_token_requests == 0, array.len(status_codes_of_two_header_requests) == 100, array.all(status_codes_of_two_header_requests, Same(401))].
```

#### AC-SEC-013.4 — Monotonic expiry
- **Criterion:** For 100 pairing tokens issued and then not used past their deadline, a simulated backward wall-clock step of one hour leaves each token expired (`err:permission.token_expired`) in 100 of 100 cases. For 100 agent tokens, an idle period of `AGENT_TOKEN_IDLE_MS` removes each token in 100 of 100 cases, and an authenticated request within the period resets it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [PairingTokens(100, IssuedUnused()), AgentTokens(100)].
do := [wall_clock_back_one_hour, idle_for_agent_token_idle_ms, authenticated_request_within_period].
expect := [array.len(codes_of_pairing_tokens) == 100, array.all(codes_of_pairing_tokens, Same(Err("permission.token_expired"))), array.len(agent_token_present_after_idle) == 100, array.all(agent_token_present_after_idle, Same(false)), array.all(agent_token_present_after_request_within_period, Same(true))].
```

#### AC-SEC-013.5 — Closed session and races
- **Criterion:** After `agent.close`, the token of that session is refused with `err:permission.token_invalid` in 100 of 100 cases. For 200 races of two pair frames carrying one unconsumed token, exactly one pair succeeds and the other returns `err:permission.token_used` in 200 of 200 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [ClosedSessions(100, "agent.close"), Races(200, TwoPairFrames(), OneUnconsumedToken())].
do := [send_each].
expect := [array.len(codes_of_closed_session_tokens) == 100, array.all(codes_of_closed_session_tokens, Same(Err("permission.token_invalid"))), array.len(successful_pairs_per_race) == 200, array.all(successful_pairs_per_race, Same(1)), array.all(codes_of_other_pair, Same(Err("permission.token_used")))].
```

### REQ-SEC-014 — Bridge frames are sequenced and replays are refused
- **Statement:** A bridge accepts a frame only when its `seq` is exactly `last_seq + 1`; a duplicate or older `seq` is refused with `err:permission.replay_detected` and does not run; a gap closes the bridge.
- **Priority:** must

#### AC-SEC-014.1 — Sequence matrix
- **Criterion:** For 10,000 generated frame streams with random duplicates, reorderings and gaps, every frame with `seq <= last_seq` is refused and no refused frame runs; a stream containing a gap closes with `4400` at the gap. Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, frame_stream,
        all(I, u64,
            holds(I < array.len(frames(S)) and seq(frame_at(S, I)) =< bridge.last_seq_before(S, I))
            => holds(bridge.outcome(S, I) == Err("permission.replay_detected") and (\+ bridge.frame_ran(S, I))))
        & (holds(bridge.gap_index(S) \== None())
            => holds(bridge.close_code(S) == Some(4400) and bridge.closed_at(S) == bridge.gap_index(S)))).
evidence := sampled(gen.FrameStream, 10000).
```

### REQ-SEC-034 — Edge deadlines free connection slots
- **Statement:** A connection that stops sending a request, a body or any byte before it is paired is closed within its deadline, and its slot is freed.
- **Priority:** must

#### AC-SEC-034.1 — Slow headers
- **Criterion:** For 100 clients that send one header byte every 5 seconds, each connection is closed within `header_read_ms` plus 1,000 ms, and the open-connection count returns to its prior value in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [SlowHeaderClients(100, ByteIntervalMs(5000))].
do := [send_each, observe_open_connections].
expect := [array.len(close_delays_ms) == 100, max(close_delays_ms) =< header_read_ms + 1000, array.all(open_connection_counts_after, Same(open_connection_count_before))].
```

#### AC-SEC-034.2 — Silent unpaired connections
- **Criterion:** For 100 connections that open and send nothing, each is closed within `unpaired_idle_ms` plus 1,000 ms, and the open-connection count returns to its prior value in 100 of 100 cases; a 65th connection is answered `503` in 100 of 100 cases while 64 are open.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [SilentConnections(100), OpenConnections(64), AttemptsOf65th(100)].
do := [open_each, observe_open_connections].
expect := [array.len(close_delays_ms) == 100, max(close_delays_ms) =< unpaired_idle_ms + 1000, array.all(open_connection_counts_after, Same(open_connection_count_before)), array.len(statuses_of_65th) == 100, array.all(statuses_of_65th, Same(503))].
```

### REQ-SEC-036 — A CLI run holds Human authority only with its credential
- **Statement:** A CLI run acts as `cli` with Human trust only when it presents a valid CLI credential, and it may name only `cli` or its agent session as its actor.
- **Priority:** must

#### AC-SEC-036.1 — Unverified runs hold nothing
- **Criterion:** For 100 generated CLI runs without a credential, each issuing a Write, HistoryRewrite, ExportUnaccepted or `host.user` command, every command returns `err:permission.denied` and the state is unchanged in 100 of 100 cases; the run's audit record has `authenticated = false` in 100 of 100 cases. A run with a wrong credential is refused with `err:permission.token_invalid` in 100 of 100 cases, and its audit record is `CliRun` with `authenticated = false` and actor `cli-unauthenticated` (audit-and-secrets.md C7) in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [CliRuns(100, WithoutCredential(), ["Write", "HistoryRewrite", "ExportUnaccepted", "host.user"]), CliRuns(100, WithWrongCredential())].
do := [send_each].
expect := [array.len(codes_of_unverified_commands) == 100, array.all(codes_of_unverified_commands, Same(Err("permission.denied"))), state_hashes_after == state_hashes_before, array.all(audit_authenticated_of_unverified_runs, Same(false)), array.len(codes_of_wrong_credential_runs) == 100, array.all(codes_of_wrong_credential_runs, Same(Err("permission.token_invalid"))), array.all(audit_records_of_wrong_credential_runs, Same(CliRun(false))), array.all(audit_actors_of_wrong_credential_runs, Same("cli-unauthenticated"))].
```

#### AC-SEC-036.2 — Actor restriction
- **Criterion:** For 300 generated invocations of a verified CLI run, with random combinations of options and environment values (including values that name `user`, `host`, `sdk` or an agent session), the actor of every run is `cli` with Human trust in 300 of 300 cases, because no option names an actor (ADR-0811, ADR-1017). A run that presents no credential or a wrong one holds no Human authority (AC-SEC-036.1).
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, cli_invocation,
        holds(cli.credential_state(I) == Valid())
        => holds(actor(cli.run(I)) == "cli" and trust(cli.run(I)) == Human()))
    & all(I, cli_invocation,
        holds(cli.credential_state(I) \== Valid())
        => holds(trust(cli.run(I)) \== Human())).
evidence := [sampled(gen.VerifiedCliInvocation, 300), universal].
```

### REQ-SEC-037 — Each connection maps to exactly one actor with a defined trust
- **Statement:** Every connection kind of capabilities.md §3.1 maps to exactly one `ActorId` and trust class, depending on its token state; reserved actor names are never assigned to an agent.
- **Priority:** must

#### AC-SEC-037.1 — Connection matrix
- **Criterion:** For each of the 8 connection kinds of `ConnectionKind` against each of 6 token states (valid, expired, consumed, unknown, closed session, two headers), the boundary produces the actor and trust of capabilities.md §3.1 in 48 of 48 combinations when the connection kind carries no token (`HostInternal`, `NativeUi`, `CliUnverified`) or the token is valid, and produces no actor and no trust, the request being refused with status 401 and `err:permission.token_invalid`, when the connection kind carries a token and the token state is not valid (capabilities.md §3.1 rule "Token state", host-hardening.md T7 and T8); a `Bootstrap` connection's `cmd:agent.open` with profile `author` at `Project` scope succeeds in 100 of 100 cases, at `Host` scope returns `err:permission.invalid_scope` with `scope_kind = "host"` in 100 of 100 cases (grants.md §4 step 1, G8b and G9), and any other command is refused in 100 of 100 cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, connection_kind, all(S, token_state,
        holds(((\+ (K == HostInternal() or K == NativeUi() or K == CliUnverified())) and S \== Valid()
               -> boundary.connection_outcome(K, S) == Err("permission.token_invalid")
                  and boundary.connection_status(K, S) == 401
                  and boundary.connection_actor(K, S) == None()
                  and boundary.connection_trust(K, S) == None()
               ; boundary.connection_actor(K, S) == Some(connection.actor(K))
                 and boundary.connection_trust(K, S) == Some(connection.trust(K))))))
    & all(P, envelope_case, holds(is_ok(transition(state(P), envelope(P)))))
    & all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.invalid_scope")
              and error_detail(transition(state(P), envelope(P)), "scope_kind") == "host"))
    & all(P, envelope_case, holds(transition(state(P), envelope(P)) == Err("permission.denied"))).
evidence := [exhaustive, sampled(gen.BootstrapOpenCase("author", "project"), 100), sampled(gen.BootstrapOpenCase("author", "host"), 100), sampled(gen.BootstrapOtherCommandCase, 100)].
```

#### AC-SEC-037.3 — Bridge refused host and Host-scope commands
- **Criterion:** For 100 generated commands from the `bridge` actor, each naming a `host.*` capability (`app.tick`, `effect.result`) or a `Host`-scope `ScopeArg`, returns `err:permission.denied` or `err:permission.invalid_scope` in 100 of 100 cases, and the bridge's grants are unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              or transition(state(P), envelope(P)) == Err("permission.invalid_scope"))
        & holds(permission.grants_of(runtime.state_after(state(P), envelope(P)), "bridge") == permission.grants_of(state(P), "bridge"))).
evidence := sampled(gen.BridgeHostCommandCase, 100).
```

#### AC-SEC-037.2 — Reserved names refused for agents
- **Criterion:** For 100 generated `cmd:agent.open` requests whose actor id is one of `host`, `user`, `cli`, `sdk`, `cli-unauthenticated`, `bootstrap`, `bridge`, the command returns `err:permission.invalid_name` with `reason = "reserved"` in 100 of 100 cases, and no session is created.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, envelope_case,
        holds(transition(state(P), envelope(P)) == Err("permission.invalid_name")
              and error_detail(transition(state(P), envelope(P)), "reason") == "reserved"
              and agent.session_count(runtime.state_after(state(P), envelope(P))) == agent.session_count(state(P)))).
evidence := sampled(gen.ReservedActorOpenCase(["host", "user", "cli", "sdk", "cli-unauthenticated", "bootstrap", "bridge"]), 100).
```

## 8. Testing

See [tests.md](tests.md) (TEST-SEC-011 to TEST-SEC-017 and TEST-SEC-043 to TEST-SEC-050 verify the criteria of this file).
