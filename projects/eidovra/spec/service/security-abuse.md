# Service security, audit, keys, quotas and abuse

Owner: SVC. Decisions: ADR-1604 (server-readable content encrypted at rest), ADR-1601 (accounts), ADR-1605 (rights),
ADR-1606 (deletion), ADR-1608 (browser page shape). Basis: `security/threat-model.md` (L7 amended), `security/supply-chain-and-wasm.md`.

## 1. Trust levels

| Party | Trusted for | Not trusted for |
|---|---|---|
| The service's code and operators | holding content readable to perform rooms, verification, thumbnails, server exports and hosted agents (ADR-1604) | reading content outside break-glass (§5); every operator access is audited in the project's log |
| A signed-in client | nothing it says about others: its proposals are decided by the room, its pushes are verified by replay, its claimed actor and replica are checked (`sync.md` §4) | its own local state, which it may change at will |
| A guest | viewing a link's scope | anything else |
| An agent | what its grants allow (`hosted-mcp.md` §3) | instructions in content: text from other actors is `UntrustedText` |
| OpenID Connect providers | asserting the identity of a subject | anything about access to projects |

## 2. The hosted page policy

The hosted service serves the browser application's pages (`platforms/browser-host.md`) with this response policy, which replaces the
static-host policy of `supply-chain-and-wasm.md` C2 for the hosted origin:

| Header | Value |
|---|---|
| `Content-Security-Policy` | `default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; img-src 'self' blob: data:; connect-src 'self' wss://<service-host>; worker-src 'self'; font-src 'self'; frame-ancestors 'none'; form-action 'self' <allow-listed provider origins>; base-uri 'none'` |
| `Cross-Origin-Opener-Policy` | `same-origin` |
| `Cross-Origin-Embedder-Policy` | `require-corp` |
| `Strict-Transport-Security` | `max-age=63072000; includeSubDomains` |
| `Referrer-Policy` | `no-referrer` |
| `Permissions-Policy` | `camera=(), microphone=(), geolocation=(), publickey-credentials-get=(self), publickey-credentials-create=(self)` |

User content (thumbnails, exports, downloads) is served from a separate origin with `Content-Disposition: attachment` and
`X-Content-Type-Options: nosniff`, never from the application's origin.

## 3. Credentials

| Credential | Stored as | Never |
|---|---|---|
| session, access, refresh, room ticket, invite, link tokens | BLAKE3 derive-key hash with a per-kind context (`accounts.md` A5, `sharing.md` §6) | logged, placed in a URL query, sent to a third party, readable from script (session cookie is `HttpOnly`) |
| passkey public keys | as registered | exported |
| provider client secrets, KMS credentials | the deployment's secret store | in the repository, the database or a log |

## 4. Audit

### type:AuditRecord

- **Owner:** SVC

```rust
pub struct AuditRecord {
    pub at: Timestamp,
    pub project: Option<Id<Project>>,          // the project's log, or the account's log when None
    pub by: AuditActor,                        // an account actor, an operator, an agent client, or Service
    pub action: AuditAction,                   // sign-in, identity linked, share created/changed/removed, invite created/accepted/revoked,
                                               // link created/revoked, ownership offered/accepted, project deleted/restored/purged,
                                               // download_full used, server export, push, room revocation, agent client authorized/revoked,
                                               // operator break-glass access, quota or abuse action
    pub target: Option<AuditTarget>,           // the actor, group, share, link or invite acted on
    pub code: Option<ErrCode>,                 // for refusals that are audited (repeated failed sign-ins, abuse refusals)
}
```

- An audit record carries identifiers and codes, never project content and never personal data other than actor ids (A3).
- The owner reads the project's log; an account reads its own log. Records are append-only for the service's code; they are kept
  for `limit.svc_audit_retention_days` days, and a project's records are kept after its purge for that time (the tombstone's history).
- A step that emits `Audit` returns its result only after the record is durable (REQ-SVC-014).

## 5. Keys and break-glass

- Each project has a data key (AES-256-GCM) created at project creation, wrapped by a key-management key that never leaves the key
  service. Objects, refs, room log records and upload records are encrypted with it; nonces are 96-bit random per record.
- Account records are encrypted with a per-account data key in the same way.
- Rotation: the wrapping key rotates every `limit.svc_kek_rotation_days` days without re-encrypting data; a project's data key is
  re-created and its data re-encrypted on owner request or after a suspected exposure.
- Purge destroys the data key (ADR-1606), which makes every backup of the project's objects unreadable.
- Break-glass: an operator reads a project's content only for a named support case or a legal obligation, through a request that
  writes an audit record to the project's log before the read; the owner sees it.

## 6. The sandbox for verification, rendering and agents

`Verify`, `Render` and agent sessions run the core in a process sandbox per job: no network, no file system outside its job directory,
memory at most `limit.svc_job_memory_bytes`, wall time at most `limit.svc_job_wall_ms`, and the core's own job and work limits
(`architecture/effects-jobs.md`). A job that exceeds a limit fails with `err:svc.job_limit`; for a push this refuses the push.

## 7. Quotas, rates and abuse

| Kind | Rule | Refusal |
|---|---|---|
| Storage per account | sum of `ProjectRecord.bytes` of owned projects at most `limit.svc_account_bytes_max` | `err:svc.quota_exceeded` |
| Storage per project | at most `limit.svc_project_bytes_max` (`storage.md` §6) | `err:svc.quota_exceeded` |
| Owned projects | at most `limit.svc_projects_per_account_max` | `err:svc.quota_exceeded` |
| Request rate per account | at most `limit.svc_requests_per_minute` service requests | `err:svc.rate_limited` (HTTP 429 with `Retry-After`) |
| Sign-in failures | after `limit.svc_sign_in_failures_max` failures for one identity key within `limit.svc_sign_in_window_ms`, further attempts for it wait to the window's end | `err:auth.throttled` |
| Rooms and proposals | the room limits of `collaboration/index.md` §14 | the room codes |
| Agents | `hosted-mcp.md` §5 | `err:svc.rate_limited` |
| Abuse reports | any account may report a project opened by a link or a share; an operator may suspend an account or disable a project's links, each audited | `err:account.suspended`, `err:share.link_disabled` |

Quota refusals never lose work: a refused push leaves the client's revisions in its local replica, and a room that refuses a proposal
for quota sends `Rejected` with the code, so the client keeps the command in its queue (`collaboration/index.md` §12).

## 8. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_audit_retention_days` | `400` | days | `REQ-SVC-014` |
| `limit.svc_kek_rotation_days` | `90` | days | `REQ-SVC-019` |
| `limit.svc_job_memory_bytes` | `4294967296` | bytes (4 GiB) | `REQ-SVC-010` |
| `limit.svc_job_wall_ms` | `120000` | milliseconds | `REQ-SVC-010` |
| `limit.svc_account_bytes_max` | `10737418240` | bytes (10 GiB) | `REQ-SVC-013` |
| `limit.svc_projects_per_account_max` | `200` | owned projects | `REQ-SVC-013` |
| `limit.svc_requests_per_minute` | `600` | service requests per account | `REQ-SVC-013` |
| `limit.svc_sign_in_failures_max` | `10` | failures per identity key | `REQ-SVC-013` |
| `limit.svc_sign_in_window_ms` | `900000` | milliseconds | `REQ-SVC-013` |
