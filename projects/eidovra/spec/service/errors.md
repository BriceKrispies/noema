# Error codes of the hosted service

Owner: SVC. Namespaces `auth`, `account`, `share`, `sync` and `svc` (ADR-1600). These codes are returned by service requests
(`index.md` §1) and by the `Sync` effect's failures (`sync.md`); none is the outcome of a core command except
`err:share.download_not_allowed`, which the client's edge raises for a hosted project (`sharing.md` §4). A code that would reveal
whether a project, document, account or token exists is the same for "does not exist" and "not visible to you".

## 1. auth.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:auth.issuer_not_allowed` | the OpenID Connect issuer is not on the allow-list | `accounts.md` §3.1 |
| `err:auth.code_invalid` | the provider refused the authorization code, the PKCE verifier or the redirect | `accounts.md` §3.1 |
| `err:auth.id_token_invalid` | the ID token's signature, issuer, audience, nonce, expiry or age check failed | `accounts.md` §3.1 |
| `err:auth.challenge_invalid` | the WebAuthn challenge is unknown, spent or expired | `accounts.md` §3.2 |
| `err:auth.unknown_credential` | no account has this passkey | `accounts.md` §3.2 |
| `err:auth.assertion_invalid` | the WebAuthn assertion does not verify, or its sign count regressed | `accounts.md` §3.2 |
| `err:auth.refresh_reused` | a refresh token was used twice; its whole family is revoked | `accounts.md` §4 |
| `err:auth.session_invalid` | no valid, unexpired, unrevoked credential for a request that needs one | `accounts.md` §4, `hosted-mcp.md` §3 |
| `err:auth.throttled` | too many failed sign-ins for this identity key in the window | `security-abuse.md` §7 |

## 2. account.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:account.suspended` | the account is suspended | `accounts.md` §3, `security-abuse.md` §7 |
| `err:account.last_method` | removing the account's last sign-in method | `accounts.md` A4 |
| `err:account.owns_projects` | deleting an account that owns live projects without `delete_owned` | `accounts.md` §6 |
| `err:account.confirmation_required` | a destructive account request without `confirmed = true` | `accounts.md` §6 |
| `err:account.not_found` | no account matches the exact handle or e-mail, or its owner disabled lookup | `sharing.md` §5 |

## 3. share.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:share.invite_invalid` | the invite token is unknown, used, revoked, expired, meant for another account, or its project is not active | `sharing.md` §6.1 |
| `err:share.download_not_allowed` | an export without `download_exports` or a full download without `download_full` | `sharing.md` §4 |
| `err:share.link_disabled` | the link was revoked, has expired or was disabled after an abuse report | `sharing.md` §6.2, `security-abuse.md` §7 |

## 4. sync.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:sync.not_found` | the project does not exist or the caller has no role on it | `sync.md` §3, §4; `hosted-mcp.md` §3 |
| `err:sync.document_scope` | a document-scoped member asked for objects by hash | `sync.md` §3 |
| `err:sync.too_many_objects` | a fetch names more than `limit.svc_fetch_objects_max` hashes | `sync.md` §3 |
| `err:sync.object_corrupt` | a pushed object's bytes do not hash to its stated hash | `sync.md` §4 |
| `err:sync.foreign_actor` | a pushed new revision names an actor other than the pusher | `sync.md` §4 |
| `err:sync.foreign_replica` | a pushed new revision names a replica registered to another account | `sync.md` §4 |
| `err:sync.schema_mismatch` | the client writes a schema other than the project's | `sync.md` §4, §6 |
| `err:sync.branch_live` | a push moves a shared branch or the `project` branch while the project's room is open | `sync.md` §4; `collaboration/index.md` §3 |
| `err:sync.head_moved` | an update's `expected_old` is not the branch's current head | `sync.md` §4 |
| `err:sync.push_too_large` | a push adds more than `limit.svc_push_revisions_max` revisions | `sync.md` §4 |
| `err:sync.replay_mismatch` | replaying a pushed revision does not give its stated root; details `revision` | `sync.md` §4 |
| `err:sync.unauthorized_revision` | a pushed revision's command is not allowed by the pusher's grants; details `revision` | `sync.md` §4 |

## 5. svc.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:svc.quota_exceeded` | a storage, project-count or share quota would be exceeded | `security-abuse.md` §7, `sync.md` §4, `sharing.md` §8 |
| `err:svc.rate_limited` | a request or tool-call rate limit is exceeded; details `retry_after_ms` | `security-abuse.md` §7, `hosted-mcp.md` §3 |
| `err:svc.room_open` | a request that needs the project's room closed was made while it is open | `storage.md` §5 |
| `err:svc.job_limit` | a verification, render or agent job exceeded its memory or wall limit | `security-abuse.md` §6 |
