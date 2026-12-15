# Threat model

Owner: SEC. Index: [index.md](index.md). Sources: brief §15 (permission boundaries, browser sandboxing, filesystem restrictions,
network security) and §17 (recovery and integrity of persisted data); MCP [security.md](../mcp/security.md) §6 (threats T1 to T10,
which this model subsumes). Every mitigation names the requirement that makes it testable.

## 1. Assets

| Id | Asset | Why it matters |
|---|---|---|
| A1 | Project documents and their history | Authored work; loss or silent change is the worst outcome |
| A2 | Files outside the project (the export root and anything else on disk) | Must not be written, overwritten or read by a remote or agent actor |
| A3 | Host tokens (pairing, agent, discovery and CLI credential) | Possession grants the capabilities of their session or of the user |
| A4 | Integrity of agent work | An agent's changes must stay on its branch until a human promotes them |
| A5 | Availability of the host and the browser | A client must not exhaust memory, CPU or the loopback port |
| A6 | The audit trail | It must show what was done, and tampering must be detectable |

## 2. Trust levels

| Level | Principal | Trust | Authority |
|---|---|---|---|
| L0 | The local user at the keyboard | Trusted | Everything the host grants `Human` (capabilities.md §3.2), through the native interface |
| L1 | The host process and its adapters | Trusted code; receives untrusted data | `Host` trust |
| L2 | A CLI run started by the user, or an in-process SDK client | A CLI run acts as the user only with the CLI credential | `Human` trust and actor `cli` when the credential is presented (ADR-1010, ADR-1017, host-hardening.md §2.4). Without it the actor is `cli-unauthenticated` and holds no authority. The in-process SDK client runs as actor `sdk` with no credential. A remote SDK client is an agent session (L3, ADR-0817). Both `cli` and `sdk` hold no `host.*` capability (rulings-r1 R7.4). |
| L3 | An MCP agent session | Limited, may be manipulated by its inputs (prompt injection) | Its explicit grants only |
| L4 | A browser page on an origin | Untrusted until paired; the paired origin acts as the `bridge` actor | No authority until a one-shot pairing succeeds; then the `bridge` profile at its project |
| L5 | Content of project, asset, image, archive and synthesis files | Untrusted data | Data only; never a command, never an effect (untrusted-input.md §3) |
| L6 | Other processes of the same user | Potentially hostile | Limited to what the operating system gives a same-user process; see §5. Such a process can read the private files of §1 of audit-and-secrets.md. |
| L7 | The network | Hostile, except the configured service origin authenticated over TLS (ADR-1602) | The host and the browser page connect to no destination but the one configured service origin (`https`, `wss`, TLS 1.3); the host listens on loopback only. A build without a service origin makes no outbound connection. Remote principals of the hosted service (accounts, guests, anonymous clients) are the trust levels of `service/security-abuse.md` §1 |

## 3. Trust boundaries

```text
 [L0 user] --native UI--> [L1 host: boundary adapters] --envelopes (actor: user)--> [core: transition / query, pure]
 [L2 CLI run] --credential (ccr_) in Authorization--> [edge] --envelopes (actor: cli | cli-unauthenticated)--> [core]
                                   ^  authorize(state, env) runs inside transition (capabilities.md, grants.md §4)
 [L3 agent] --MCP HTTP, bearer token (ags_)--> [edge: Host, Origin, content type, token] --> runtime queue
 [L4 browser page] --pairing WebSocket, one-shot token (ppt_)--> [edge] --> runtime queue (actor: bridge)
 [L5 file content] --bytes--> [parsers: P1-P12, fuel, limits] --> typed values (data)
 [L6 local process] --loopback socket, discovery bearer (mct_)--> [edge]   (bind and token checks; no trust)
 [core] --effects as data--> [boundary: effect runner, filesystem-scope, PLAT adapters]
```

## 4. Threats and mitigations

| Id | Threat | Actor | Mitigation | Requirements |
|---|---|---|---|---|
| TH-01 | DNS rebinding: a page on a hostile domain resolves to 127.0.0.1 and calls the host | L4 | Host header allowlist; Origin allowlist; no wildcard CORS | REQ-SEC-011 |
| TH-02 | Simple cross-site request (form or `text/plain`) reaches the decoder | L4 | JSON-only content type, 415 before decoding | REQ-SEC-012 |
| TH-03 | A page pairs with the host without the user | L4 | One-shot 256-bit token shown to the user; origin bound at pairing; expiry | REQ-SEC-013 |
| TH-04 | Prompt injection makes an agent make destructive or unreviewed changes | L3 | Default profile holds no destructive grant; branch-scoped writes; promotion needs `branch.promote`, merges need `branch.merge`, and a confirmed destructive command needs `destructive.confirm` (ADR-1017); agents never grant; dry run | REQ-SEC-001, REQ-SEC-002, REQ-SEC-003, REQ-SEC-005 |
| TH-05 | An agent grants itself rights or opens a broader agent | L3 | Agents never grant or apply profiles; `agent.open` is bounded by the opener (G8); no agent grant at Host scope (G9) | REQ-SEC-005 |
| TH-06 | An agent uses human-only effects (file picker, external open, clipboard read) | L3 | `host.user` is refused for agents and bridges at the effect gate, and CLI and SDK runs hold no `host.user` (ADR-1017) | REQ-SEC-007 |
| TH-07 | An agent or a file escapes its root (export or import traversal, links, device names, hard links) | L3, L5 | Containment functions; no link following; reserved names refused; linked files refused for reading | REQ-SEC-015, REQ-SEC-016, REQ-SEC-017 |
| TH-08 | Decompression or pixel bomb in PNG, GIF, ASE | L5 | Bounds before allocation; decoded output budget; fuel; no archive input in version 1 (ADR-1020) | REQ-SEC-018, REQ-SEC-019, REQ-SEC-020, REQ-SEC-022 |
| TH-09 | A file runs code through the synthesis language | L5 | Pure data language; loaded data is never a command; no file references | REQ-SEC-024 |
| TH-10 | Parser crash or memory corruption from crafted input | L5, L3 | Fuzzing, no unsafe in parsers, total parsers, panics as internal errors | REQ-SEC-023, REQ-SEC-030 |
| TH-11 | Replay of an old bridge frame or pairing | L4, L6 | Consumed tokens; `seq` rule; stale command id rule (ARCH) | REQ-SEC-013, REQ-SEC-014 |
| TH-12 | A local process connects to the host | L6 | Bearer token in the `Authorization` header only; private discovery file; loopback only | REQ-SEC-010, REQ-SEC-013 |
| TH-13 | A client exhausts memory, CPU or connection slots | L3, L4, L6 | Payload, frame, header and connection limits; edge deadlines; fuel for pure jobs; session ceilings | REQ-SEC-020, REQ-SEC-022, REQ-SEC-033, REQ-SEC-034 |
| TH-14 | A compromised or vulnerable dependency | supply chain | cargo-deny, cargo-vet, unsafe policy, lockfile | REQ-SEC-029, REQ-SEC-030 |
| TH-15 | A browser page reads or writes beyond its sandbox | L4 | CSP pinned to the pairing port; import list; memory bound; OPFS only | REQ-SEC-031 |
| TH-16 | Secrets or outside paths disclosed through errors or logs | L3, L4, L6 | Redaction rules; fixed error messages | REQ-SEC-025, REQ-SEC-026 |
| TH-17 | Actions are hidden by altering the audit trail | L6 | Hash chain detects change; flush before response; commit after append | REQ-SEC-027, REQ-SEC-028 |
| TH-18 | Agent work silently overwrites human work | L3 | Agent branches are isolated; conflicts detected by PER; promotion is fast-forward only (MCP) | REQ-SEC-003; PER conflict requirements |
| TH-19 | The host becomes reachable from the network | remote | Loopback bind refused otherwise | REQ-SEC-010 |
| TH-20 | Export output reaches a path the user did not choose | L3, L2 | Export root for every client except a `cli` run, whose user-named output path is the user's own explicit choice and follows automation/cli.md §9 (no link at the final component, reserved names refused, `ExportWritten` with `path_class` and no path text for a user-named path); `ExportWritten` audit; `export.unaccepted` manual | REQ-SEC-015 (AC-SEC-015.5), REQ-SEC-028 |
| TH-21 | A torn or interrupted write, or a truncated pack, yields a silently divergent project | L6 (crash), L5 | Append-only records with checksums; recovery stops at the last valid record; failed writes never leave a silently divergent project; `fuzz_pack_read` | REQ-SEC-023; PER REQ-PER-011, REQ-PER-013, REQ-PER-015, REQ-PER-023 |
| TH-22 | A stored object is substituted by another value with the same position | L6 | Objects are addressed by BLAKE3 and self-describing; the kind is checked before the body is decoded; round trip is required by `fuzz_store_object` | REQ-SEC-023; PER REQ-PER-003, REQ-PER-010 |
| TH-23 | Instructions carried by project content reach an agent as if they were commands | L5 via L3 | Free-text values in agent-visible results are typed `UntrustedText` and marked; the rule that such text is data is part of the result (REQ-SEC-035) | REQ-SEC-035 |

## 5. Out of scope and residual risks

| Item | Reason |
|---|---|
| A malicious administrator or root user, or a compromised operating system | No software boundary can hold against them |
| A same-user process that reads the discovery file or `cli.key` while the host runs | The files are private to the user; the same user can already read the project. Accepted (ADR-1005, ADR-1010) |
| A same-user process that runs commands and reads `cli.key`, and so acts as the user through the CLI | The product has no keystore; the CLI run is recorded (`CliRun`), and MCP never discloses files (host-hardening.md K5). Accepted (ADR-1010) |
| Eavesdropping on loopback traffic by a same-user process | Loopback is unencrypted; the remedy needs a trusted certificate. Accepted (ADR-1005) |
| Truncation of the newest audit records, undetected | Nothing refers to the head; there is no external anchor. Accepted (ADR-1015) |
| Rollback of a project file to an older valid revision | The older file is a valid project; detection needs an external anchor. The revision history shows the rollback to its user. Accepted (ADR-1005) |
| Side channels (timing of unrelated operations, cache behaviour) | Token lookups are by hash of a 256-bit secret (T2); other side channels are not in scope |
| A user who runs an untrusted host binary | The host is the trust root of the user's own machine |
| Physical access | Out of scope |
| Denial of service by a same-user process that controls the host | Same-user processes can stop the host at will |

## 6. Assumptions

| Id | Assumption |
|---|---|
| AS-1 | The operating system's random number source is secure (contracts §12 relies on it for seeds and tokens). |
| AS-2 | The operating system's file ACLs and permission bits protect the private data directory from other users. |
| AS-3 | The browser enforces CSP, same-origin rules and Local Network Access as documented for the supported versions (supply-chain-and-wasm.md §3). |
| AS-4 | The user chooses the pairing origin, the pairing project and the export root; the product never picks them. |

## 7. Requirements

### REQ-SEC-032 — Every threat has a mitigation requirement or a recorded acceptance
- **Statement:** Every threat of §4 names at least one requirement of this area or of PER that mitigates it, and every item of §5 is recorded with a reason; this document lists no threat without a mitigation.
- **Priority:** must

#### AC-SEC-032.1 — Traceability of the threat table
- **Criterion:** Every `REQ-SEC-` identifier named in the §4 table is defined in this area, every threat id TH-01 to TH-23 appears in §4 exactly once, and every residual risk of §5 names its reason, with the accepted ones naming an ADR. Zero exceptions, checked by reading the document against the requirement index.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read threat-model.md section 4 against the requirement index: each REQ-SEC identifier named in the table is defined in the SEC area",
               "count the rows of threat-model.md section 4 by threat id TH-01 to TH-23",
               "read threat-model.md section 5: each residual risk names its reason, and each accepted one names an ADR"].
expect := [undefined_req_sec_identifiers == 0, threat_ids_not_exactly_once == 0, residual_risks_without_reason == 0, accepted_residual_risks_without_adr == 0].
```

#### AC-SEC-032.2 — Persisted-data mitigations exist
- **Criterion:** Every `REQ-PER-` identifier named in the rows TH-21 and TH-22 is defined in the persistence area, and each named requirement's statement covers the threat it mitigates (torn write, truncation, substitution). Zero exceptions.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["list each REQ-PER identifier named in rows TH-21 and TH-22 of threat-model.md section 4 and look it up in the persistence area",
               "read the statement of each named requirement against the threats torn write, truncation and substitution"].
expect := [undefined_req_per_identifiers == 0, named_requirements_not_covering_their_threat == 0].
```

### REQ-SEC-035 — Free text reaching an agent is marked as data
- **Statement:** Every free-text value that an agent receives in a query or command result, and that a user or a file authored (asset names, notes, layer names, import reports, validation messages), is carried in the `UntrustedText` form, so that an agent can tell it is data and not instruction. The fields that carry such text are the fields annotated `user_authored`: the generated registry lists them under the key `user_authored` of each type (identifiers.md §8; `data-model/annotations.md` section 2). The annotation is a property of the field in its type definition. Each owner annotates the free-text fields of its own types (`data-model/annotations.md` section 1).
- **Priority:** must

### type:UntrustedText

- **Owner:** SEC

```rust
/// A free-text value authored by a person or a file. Serialized in JSON as {"untrusted_text": "<value>"}.
/// Constructing it escapes control characters; it is never decoded back into a command.
pub struct UntrustedText(String);
```

#### AC-SEC-035.1 — Registry check
- **Criterion:** The registry check reads, for each type, the key `user_authored` of the generated registry (`data-model/annotations.md` section 2). It reports (a) over the agent-visible result types of the MCP tool registry (mcp/), zero fields annotated `user_authored` whose type is not `UntrustedText`, and (b) over every `type:` of the registry, zero fields of type `String` among the fields of the five categories named in REQ-SEC-035 (asset name, note, layer name, import report, validation message) that lack the `user_authored` annotation. The check finds at least one annotated field in each of the five categories: the asset name, note and validation message fields of DATA (`data-model/annotations.md` section 3), the layer name field of ASE and the import report field of PER (the annotations raised as DEF-ASE-R9-602 and DEF-PER-R9-604). Zero exceptions.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, registry_field,
        holds(array.any(registry.agent_visible_fields(), Same(F)) and user_authored(F))
        => holds(field_type(F) == "UntrustedText"))
    & all(F, registry_field,
        holds(field_type(F) == "String" and free_text_category(F) \== None())
        => holds(user_authored(F)))
    & all(K, str,
        holds(array.any(["asset_name", "note", "layer_name", "import_report", "validation_message"], Same(K)))
        => holds(array.len(registry.annotated_fields(K)) >= 1)).
evidence := [static("registry check of the user_authored key"), static("registry check of the user_authored key"), static("registry check of the user_authored key")].
```

#### AC-SEC-035.2 — Marking round trip
- **Criterion:** For 1,000 generated results containing user-authored text with control characters and instruction-like text, every such value serializes as `{"untrusted_text": …}` in 1,000 of 1,000 cases, and the decoded text equals the original after control-character escaping, in 1,000 of 1,000 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, agent_result_case,
        all(V, str,
            holds(array.any(user_authored_texts(R), Same(V)))
            => holds(json.keys(serialized_value(R, V)) == ["untrusted_text"]
                     and untrusted_text_decode(serialized_value(R, V)) == escape_control_characters(V)))).
evidence := sampled(gen.AgentResultCase, 1000).
```

## 8. Testing

See [tests.md](tests.md). The threat table is verified by the test identifiers named in those requirements.
