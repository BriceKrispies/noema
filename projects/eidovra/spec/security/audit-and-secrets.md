# Secrets, audit log and disclosure

Owner: SEC. Index: [index.md](index.md). The agent-session audit of MCP ([agent-sessions.md](../mcp/agent-sessions.md) §6,
`AuditEntry`, written by the host itself under ADR-0810, with no audit command) is one of the payloads of this log; MCP owns that type, SEC owns the chain, the
storage rules and the security events. Decisions: [ADR-1009](../decisions/ADR-1009.md) (secrets and chain),
[ADR-1015](../decisions/ADR-1015.md) (flush and commit order, anchoring).

## 1. Secrets inventory

| Secret | Created by | Held by | Persisted? | Lifetime |
|---|---|---|---|---|
| Pairing token (`ppt_…`) | Host (OS randomness) | User (shown once), host (hash only) | Hash in memory only | 15 min default, one use |
| Agent token (`ags_…`, agent-sessions.md §2.2) | Host at `agent.open` | Agent client (in its own configuration), host (`TokenRecord` of kind `Agent`) | Never written to the project; not in the audit | Until `agent.close`, host stop, or idle expiry (host-hardening.md T6) |
| Discovery bearer token (`mct_…`, MCP security.md §4.2) | Host at start | File in the user's private data directory, and the discovery file (MCP §4.1) | The discovery file only | Until host stop; rotated at each start |
| CLI credential (`ccr_…`) | Host at start | File `cli.key` in the private data directory; the CLI run | `cli.key` only | Until host stop; rotated at each start (host-hardening.md §2.4) |
| Browser pairing origin | User preference | Preferences file | Yes; it is not secret, and it is listed in §3 | Until the user changes it |

Rules:

| Rule | Statement |
|---|---|
| S1 | A project file, a pack, an object, an export, a manifest, a report, a diagnostic record and an audit record never contains a secret of §1 (REQ-SEC-026). |
| S2 | Token plaintext exists only in the boundary that generated it, in the response to the one request that needed it, in the user's own display or configuration, and in the private files of §1. Logs and the core never hold it. |
| S3 | The discovery file and `cli.key` are readable by the current user only: on Windows the DACL grants only the current user's SID; on POSIX the mode is `0600`. A failure to set the mode refuses host start (the host exits with code 6). |
| S4 | The CLI reads its credential from `cli.key` or from the environment variable `EIDOVRA_CLI_CREDENTIAL`, never from a command-line argument (AUTO cli.md §4.2). |
| S5 | No secret is placed in an HTTP URL, a query string, a cookie or a tool argument. Bearer tokens travel only in the `Authorization` header and pairing tokens only in the `pair` frame (host-hardening.md T7). |
| S6 | Secrets are not included in `Effect::Log`, `DomainEvent` or `DiagRecord` values (ARCH). |

## 2. Audit log

### 2.1 Record

### type:SecurityAuditRecord

- **Owner:** SEC

```rust
/// One record of the persisted audit chain. The chain is per host installation.
pub struct SecurityAuditRecord {
    pub seq: u64,                      // 1, 2, 3, ... across rotated files of one installation
    pub at_ms: i64,                    // boundary wall clock (metadata only, contracts §8)
    pub actor: ActorId,                // the actor the event concerns; "host" for host events
    pub payload: AuditPayload,
    pub prev_hash: [u8; 32],           // hash of record seq-1; [0; 32] only for seq 1 of the installation (rule A3)
    pub hash: [u8; 32],                // §2.2
}
```

### type:AuditPayload

- **Owner:** SEC

```rust
pub enum AuditPayload {
    Agent(AuditEntry),                 // MCP-owned: one agent call, as agent-sessions.md §6 defines it
    Security(SecurityEvent),
}
```

### type:SecurityEvent

- **Owner:** SEC

```rust
pub enum SecurityEvent {
    HostStarted { platform: String, host_version: String, elevated: bool },   // N2
    HostStopped { clean: bool },
    CliRun { authenticated: bool },                                             // ADR-1010, ADR-1017; the run's actor is cli or cli-unauthenticated (a remote SDK client is an agent session, ADR-0817)
    PairingIssued { token_kind: TokenKind },                                    // never the token text
    PairingPaired { origin: Origin, clock: ClockKind },
    PairingRefused { reason: PairRefusal },                                     // token, origin, expired, used, network
    PermissionChanged { caller: ActorId, command: String, capability: Option<String>,
                        scope: ScopeRecord, removed_count: u32 },               // ScopeRecord: permission-commands.md §1
    AuthorizationDenied { command: String, capability: String, path_len: u16, origin: DenialOrigin },  // recorded here only; never returned to the caller (ADR-1018); grants.md section 4.2
    PathRefused { rule: String, root: RootId, quoted_name: String },            // quoted_name at most 64 bytes, escaped
    EdgeRefused { code: String, origin_present: bool },                         // host_refused, origin_refused, content_type_refused, replay_detected
    LimitRefused { limit: String, owner_code: String, input_kind: String },
    ImportRefused { input_kind: String, code: String },
    ExportWritten { path_class: PathClass, root: Option<RootId>, relative_path: Option<String>,
                    bytes: u64, content_hash: String },                         // PathClass: filesystem-scope.md §1
    AuditRotated { previous_last_hash: [u8; 32] },
    TrustedCall { session: String, command: String, profile: String },         // ADR-1168: an accepted destructive or history-rewriting call of an agent session holding the trusted profile; session is that session's ActorId text, profile is "trusted"
}
```

The enum has 15 variants. `ScopeRecord` is defined in [permission-commands.md](permission-commands.md) §1 and `RootId` in
[filesystem-scope.md](filesystem-scope.md) §1.

**Write key.** The boundary writes each `SecurityAuditRecord` with the store effect `Effect::Store` (contracts §5), as the
request `StoreRequest::AppendAudit { record: SecurityAuditRecord }` to the location `StoreLocation::Audit`, which is the
directory `audit` of rule A1 in the user's private data directory. It is not a project store: it holds no project, no
revision and no branch, so it is never part of an undo group. The append is synchronous (A5). Its result is the record's
`hash` or an error. The runtime's `append_audit` (runtime.md §2, rule R3a) makes the append before the new session state is
stored, and a failed append discards that state (A7). `StoreRequest` and `StoreLocation` are owned by PER
(persistence/store-api.md), which adds the variant and the location; that addition is a deficiency raised for PER.

`AuditEntry` (MCP) is the only payload type defined outside this file. `command` strings are canonical command ids
(`cmd:permission.grant`), or query ids (`qry:…`) for the `Query` origin of `AuthorizationDenied`. The one other value is
`host-config.read`, which names the boundary read of `host-config.json` (§3) in the `PermissionChanged` record of that key;
no command produces it. `root` is the root's name (`export`, `project`), never its path. `relative_path` is relative to
its root and passes filesystem-scope §2.1. For `ExportWritten` with `path_class` `RootRelative`, `root` and `relative_path`
are present. For a user-named path (`UserNamedAbsolute`, `UserNamedRelative`) both are absent: the record holds the class
and no path text.

### type:ClockKind

- **Owner:** SEC

```rust
pub enum ClockKind { Monotonic }   // the only clock of expiry (host-hardening.md §2.3); recorded so verifiers see its source
```

### type:PairRefusal

- **Owner:** SEC

```rust
pub enum PairRefusal { Token, Origin, Expired, Used, Network }
```

### type:DenialOrigin

- **Owner:** SEC

```rust
/// Where a refusal with err:permission.denied happened (grants.md section 4.2). One record per refusal, with one origin.
pub enum DenialOrigin {
    Command,            // authorize refused a command envelope
    TransactionChild,   // authorize refused a cmd:txn.apply, because one child lacks its permission (capabilities.md section 4.5)
    Query,              // authorize_query refused a query envelope
    EffectEgress,       // authorize_effects refused an effect list (grants.md section 4.1)
}
```

### 2.2 Hash chain

```text
hash(record) = blake3::derive_key("eidovra.audit.v1", canonical_bytes(record with hash field omitted))
  where canonical_bytes is the canonical encoding of DATA (postcard with ordered maps, schema prefix),
  and record.prev_hash is part of the encoded input.

genesis: prev_hash = [0; 32] for seq 1 of the installation, which is the first record of the first file.

verify_set(files, oldest anchor):
  1. The oldest retained file's first record must be AuditRotated, or be seq 1 with prev_hash [0; 32]. Its prev_hash
     is an anchor: it is accepted and not checked, because its predecessor may have been deleted by retention (A4).
  2. For each record in seq order: recompute hash; check prev_hash equals the previous record's hash (or the anchor
     for the first record of the set); check seq is exactly one more than the previous seq.
  3. The first record whose check fails gives the reported seq. A seq gap in the middle of the set is a failure.
```

The chain detects corruption, truncation in the middle, deletion in the middle, reordering and naive edits. It does not
authenticate the writer: there is no key, because a key held on the same machine would be readable by the same user. The
limitation is recorded in ADR-1009, ADR-1015 and §5. The newest records (the head) can be truncated without detection,
because nothing later refers to them; this is in §5.

### 2.3 Storage and rotation

| Rule | Statement |
|---|---|
| A1 | The log lives in the user's private data directory (PLAT path), in the directory `audit`, as files `audit.log` (current) and `audit.1.log` … `audit.7.log` (rotated). |
| A2 | Each line is one record encoded as canonical JSON (serialization of DATA), followed by `\n`. A line never exceeds 16 KiB; a longer record is refused at construction with `err:permission.audit_record_too_large` (permission-commands.md §5). The command that would record it fails, changes no state, and no partial line is written. |
| A3 | Rotation happens when `audit.log` would exceed 16,777,216 bytes (16 MiB). The new file's first record is `AuditRotated`, and its `prev_hash` is the hash of the last record of the previous file, so the chain continues across files. |
| A4 | Retention: the current file and 7 rotated files, 128 MiB maximum. When a rotation would create an eighth rotated file, the oldest rotated file (`audit.7.log`) is deleted first. Remaining files still verify under verify_set step 1. |
| A5 | Every `SecurityEvent` is appended and flushed before the response that caused it is sent. Records are never buffered. |
| A6 | If an append fails, the failed command returns `err:permission.audit_unavailable`, and the host answers all new bridge and HTTP requests with `503` (body: the error object of `err:permission.audit_unavailable` with no details) until an append succeeds. A stdio agent call receives the same code in its JSON-RPC result, and every stdio call is refused with it until an append succeeds. The failure is written to the diagnostic ring, and the state from before the failed command is kept (A7). |
| A7 | Commit order. For a `permission.*` command and for every recorded event, the boundary runs `transition`, appends and flushes the record, commits the new session state, and then sends the response. A failed append discards the new state. |

### 2.4 Recording rules

| Rule | Statement |
|---|---|
| C1 | Every `permission.*` command that succeeds records `PermissionChanged` with its caller, its command id, the capability, the scope record and `removed_count` (zero for a grant). A refused one records `AuthorizationDenied` when the cause is authorization, with the origin of grants.md section 4.2 (`denial_record` or `denial_query_record`). |
| C2 | Every `err:permission.*` edge refusal of §5 of permission-commands.md records `EdgeRefused` or `PairingRefused`. |
| C3 | Every refused path records `PathRefused`. |
| C4 | Every export that writes a file records `ExportWritten` with the content hash of the written bytes. |
| C5 | Every agent call records the MCP `AuditEntry` (agent-sessions §6), unchanged. |
| C6 | An event is recorded once. A retried request records one event per attempt, each with its own `seq`. |
| C7 | Every CLI run connected to the host records `CliRun` at start, with `authenticated` set from ADR-1010 and the actor field set to `cli` for a valid credential and to `cli-unauthenticated` for no credential or a wrong one. A run with a wrong credential records `CliRun { authenticated: false }` with actor `cli-unauthenticated`; this is an audit label only. Its requests are refused at the edge with `err:permission.token_invalid` and no envelope is built for it, so it holds no authority (host-hardening.md K4). |
| C8 | Every destructive or history-rewriting call made under the `trusted` profile (ADR-1168) is recorded as `TrustedCall`, when the call is accepted and executed. A call is destructive or history-rewriting when its required permissions include `destructive.confirm` or `history.rewrite`, or its payload has `confirmed = true`. The record names the agent session (`session`, the session's ActorId text), the actor of the outer record (the same ActorId), the canonical command id (`command`) and the profile `trusted`. It is appended before the response (A5, A7) like every other record. A refused call records only `AuthorizationDenied` (C1), and a dry run records nothing. |

## 3. Preferences and non-secret configuration

The preference file holds these keys. Each key is named once with its Rust field and its unit. The one exception is
`mcp.allow_destructive`, which is not a preference: its store is the host configuration file, and PLAT owns its store,
default and load path (platforms/native-host.md section 10.2).

| Preference key | Rust field | Unit and type |
|---|---|---|
| `pairing.origins` | `EdgePolicy::allowed_origins` | set of `Origin` text |
| `pairing.port` | the port of `EdgePolicy::listen` | `u16` |
| `pairing.token_ttl_ms` | `EdgePolicy::pairing_ttl_ms` | milliseconds, `u64`, `60000..=900000` |
| `export.root` | `CanonicalRoot` with `RootId::Export` | path, canonicalized at start |
| `policy` | `GrantPolicy` | JSON, validated by permission-commands.md §2 `set_policy` rules |
| `mcp.allow_destructive` | Rust field `allow_destructive: bool` of the start-up input of each MCP connection (`mcp/security.md` section 3.2) | boolean: the JSON literal `true` or `false`, default `false`; stored in `host-config.json` (platforms/native-host.md section 10.2), not in the preference file |

The file is loaded at start and validated with the same rules as `permission.set_policy`. A value that fails validation
refuses the file with `err:permission.policy_invalid` (for the policy) or `err:permission.bind_refused` (for the listen
address). Changing a preference that affects security is itself recorded as `PermissionChanged` (for the policy) or
`HostStarted` at the next start (for ports and roots).

`mcp.allow_destructive` has no validation error. A value that is not the JSON literal `true` (a string, a number, `null`,
a duplicate key, an unreadable or oversized file, or invalid JSON) reads as `false` and is refused with no error to the
caller, as native-host.md section 10.2 defines. The effective value of the key is `true` or `false` after the rule above. The first read of a
process starts from the default `false`. A read whose effective value differs from the effective value of the previous read
(of the same process) appends one `PermissionChanged` record before the new value applies to any connection, with these
fields: `caller` `host`; `command` `host-config.read` (§2.1); `capability` `Some("mcp.allow_destructive")`; `scope` the
`ScopeRecord` `{ kind: "host", project: None, document: None, branch: None }` (permission-commands.md §1); `removed_count` `0`.
A read that finds no change records nothing. A change of the key is therefore always a recorded security event, and
AC-SEC-028.5 verifies it.

## 4. Disclosure

Messages that reach a client follow REQ-SEC-025 and permission-commands.md §5. A client never learns:

- the absolute path of any file outside its root;
- whether a token exists when the token is wrong (`token_invalid` for unknown and wrong alike);
- the stored hash of a token;
- another actor's grants unless it holds `Read(permission)` at Host scope.

## 5. Residual risks

| Risk | Why it remains | Mitigation |
|---|---|---|
| Loopback HTTP and WebSocket are not encrypted | TLS on loopback needs a certificate trusted by browsers, which the product does not ship | Tokens are one-shot or short-lived; the bridge is bound to one origin; the risk requires code running as the same user, which the threat model places out of scope (ADR-1005) |
| The audit chain is not authenticated | A same-user process can rewrite and recompute the chain | The chain detects accidental corruption and naive edits; the discovery, credential and audit files are private to the user (S3) |
| The newest audit records can be truncated undetected | Nothing later refers to the head, and there is no external anchor | Accepted (ADR-1015); the head is the most recent records only |
| A same-user process that runs commands can read `cli.key` and act as the user | The file is readable by the user; the product has no keystore (ADR-1010) | The MCP host never discloses files (K5); the event is recorded (`CliRun`); accepted under ADR-1005 |
| A paired browser page acts for the user within the `bridge` profile | Pairing is the user's consent for a project | The bridge's grants are `bridge` at `Project(p)`; it never holds `host.*` or `Read(permission)`; its grants are revoked at close (host-hardening.md §4.2) |

## 6. Requirements

### REQ-SEC-026 — No secrets in project data
- **Statement:** Project objects, packs, exports, manifests, reports and diagnostic records contain no token, token hash, pairing text, discovery text or CLI credential text.
- **Priority:** must

#### AC-SEC-026.1 — Scan of produced data
- **Criterion:** After 500 scripted sessions that open agents, pair a browser, run the CLI, export and save projects, a scan of every produced file (and of every diagnostic and audit output except the audit records' `Agent` payload fields, which carry no token) finds zero occurrences of `ppt_`, `ags_`, `mct_` or `ccr_` followed by 52 Crockford base32 characters, and zero occurrences of a stored token hash. Zero occurrences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Sessions(500, [open_agents, pair_browser, run_cli, export, save_projects]), ScanOf([produced_files, diagnostic_outputs, audit_outputs_except_agent_payload_fields]), TokenPattern(["ppt_", "ags_", "mct_", "ccr_"], Crockford(52))].
do := [run_each, scan].
expect := [token_text_matches == 0, stored_token_hash_matches == 0].
```

### REQ-SEC-027 — The audit chain verifies and detects change
- **Statement:** The audit chain verifies when unmodified, including after deletion of its oldest file; any modification, deletion from the middle or reordering of records is reported at the first affected `seq`.
- **Priority:** must

#### AC-SEC-027.1 — Tamper detection
- **Criterion:** For 1,000 generated chains of 3 to 500 records (a deletion from the middle needs at least 3 records and a swap of two adjacent records at least 2), verification succeeds for the unmodified chain in 1,000 of 1,000 cases; for each of 3 mutation kinds (byte flip in one record, record deletion from the middle, swap of two adjacent records) applied to a random record, verification fails at the first affected `seq` in 3,000 of 3,000 cases. Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, audit_chain_case,
        holds(audit.verify_set(chain(C)) == Ok())
        & all(K, audit.mutation_kind,
            holds(audit.verify_set(audit.mutate(chain(C), K, mutation_index(C, K)))
                  == Err(audit.first_affected_seq(chain(C), K, mutation_index(C, K)))))).
evidence := sampled(gen.AuditChainCase(3, 500), 1000).
```

#### AC-SEC-027.2 — Retention and missing middle file
- **Criterion:** For 200 generated multi-file chains with 7 rotated files (`audit.1.log` to `audit.7.log`, the maximum of rules A1 and A4), deleting the oldest rotated file leaves a set that verifies in 200 of 200 cases; deleting a middle rotated file makes verification fail at the first `seq` after the gap in 200 of 200 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, audit_file_chain_case,
        holds(audit.verify_set(audit.without_file(files(C), 0)) == Ok())
        & holds(audit.verify_set(audit.without_file(files(C), middle_file_index(C)))
                == Err(audit.first_seq_after_file(files(C), middle_file_index(C))))).
evidence := sampled(gen.AuditFileChainCase(7), 200).
```

### REQ-SEC-028 — Security events are recorded
- **Statement:** Every event kind of §2.1 is recorded at the point of occurrence by the rules C1 to C7, flushed before the response (A5), and every recorded event appears exactly once in the chain.
- **Priority:** must

#### AC-SEC-028.1 — Coverage matrix
- **Criterion:** For each of the 15 `SecurityEvent` variants and each of the 4 `AuthorizationDenied` paths (command, query, transaction child, effect egress), a scripted trigger produces exactly one record of that variant in 100 of 100 runs per case. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Triggers(["HostStarted", "HostStopped", "CliRun", "PairingIssued", "PairingPaired", "PairingRefused", "PermissionChanged", "AuthorizationDenied", "PathRefused", "EdgeRefused", "LimitRefused", "ImportRefused", "ExportWritten", "AuditRotated", "TrustedCall"]), Triggers([Command(), Query(), TransactionChild(), EffectEgress()]), RunsPerCase(100)].
do := [run_each].
expect := [min(records_of_variant_per_run) == 1, max(records_of_variant_per_run) == 1].
```

#### AC-SEC-028.3 — One change, one record
- **Criterion:** For 200 successful `permission.*` commands (a mix of grants, revokes, profile applications and policy changes), each produces exactly one `PermissionChanged` record naming the caller, the command, the capability and the scope record, in 200 of 200 cases; a successful no-op command (a grant that already exists, a revoke of an absent grant) records too (rule C1: every `permission.*` command that succeeds records `PermissionChanged`, with `removed_count` zero when nothing is removed).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Commands(200, "permission.*", Ok(), [grant, revoke, apply_profile, set_policy], IncludingNoOps())].
do := [run_each].
expect := [array.len(records_per_command) == 200, array.all(records_per_command, Same(1)), record_fields_of_each_command == caller_command_capability_scope_of_each_command].
```

#### AC-SEC-028.2 — Durable before response
- **Criterion:** For 100 scripted refusals, the host process is killed with no shutdown after the response is received; on restart, the record of each refusal is present in the chain exactly once in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Refusals(100)].
do := [receive_response, kill_without_shutdown, restart_host].
expect := [array.len(records_in_chain_per_refusal) == 100, array.all(records_in_chain_per_refusal, Same(1))].
```

#### AC-SEC-028.5 — A change of mcp.allow_destructive is one record

- **Criterion:** For 200 generated sequences of 1 to 5 states of `host-config.json`, each state one of: the file absent, the key `true`, the key `false`, the key absent, a string, a number, `null`, a duplicate key, invalid JSON, a file over 65,536 bytes, or an unreadable file, read at process start and at each accepted MCP connection (platforms/native-host.md section 10.2), the boundary appends exactly one `PermissionChanged` record with `caller` `host`, `command` `host-config.read`, `capability` `Some("mcp.allow_destructive")`, `scope` `{ kind: "host", project: None, document: None, branch: None }` and `removed_count` `0` for each read whose effective value differs from the previous read's effective value (the first read of a process compares with `false`), and appends none for a read without a change; the record precedes the application of the value to any connection, in 100% of reads. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [HostConfigSequences(200, 1, 5, ["file_absent", "key_true", "key_false", "key_absent", "string", "number", "null", "duplicate_key", "invalid_json", "over_65536_bytes", "unreadable"]), ReadPoints([process_start, each_accepted_mcp_connection]), PreviousValueOfFirstRead(false)].
do := [read_each].
expect := [array.all(records_of_reads_with_changed_value, Same(1)), array.all(appended_records_of_reads_with_changed_value, Same(PermissionChanged("host", "host-config.read", Some("mcp.allow_destructive"), ScopeRecord("host", None(), None(), None()), 0))), array.all(records_of_reads_without_change, Same(0)), array.all(append_position_minus_application_position, Below(0))].
```

## 7. Testing

See [tests.md](tests.md) (TEST-SEC-033 to TEST-SEC-035, TEST-SEC-051 and TEST-SEC-055).
