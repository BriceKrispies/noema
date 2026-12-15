# Accounts, sign-in, sessions and replicas

Owner: SVC. Decisions: ADR-1601 (pseudonymous actors, registered replicas, external sign-in, no password store), ADR-1608
(the sign-in carve-out of the browser page). Service model: [index.md](index.md).

## 1. Rules

| Rule | Statement |
|---|---|
| A1 | An account is identified by its `ActorId` `u.<26 base32>` (ADR-1601 item 1). It is drawn from `Entropy` at creation, redrawn while it is in use, and never changes. |
| A2 | The service stores no password, offers no password sign-in and has no password reset. Sign-in is an OpenID Connect provider of the configured allow-list or a passkey. |
| A3 | Personal data (display name, e-mail, provider subjects, passkey public keys) lives only in `Account` and `identities`. No revision, object, room log record or audit record carries any of it: audit records name actors. |
| A4 | An account has at least one sign-in method at every moment: removing the last one is refused (`err:account.last_method`). |
| A5 | Credentials (session tokens, refresh tokens, authorization codes) are 256-bit random values; only their BLAKE3 derive-key hashes are stored (context `eidovra.svc.token.v1`), compared in constant time, never logged and never placed in a URL query (security-abuse.md §3). |
| A6 | Deleting an account deletes its personal data and its identities; its actor id stays in history and is shown as "Deleted user" (ADR-1601 item 2). |

## 2. Types

### type:Account

- **Owner:** SVC

```rust
pub struct Account {
    pub actor: ActorId,                         // u.<26 base32>
    pub display_name: String,                   // 1..=64 bytes NFC; shown to people who share a project, a group or a friendship with the account
    pub handle: Option<String>,                 // [a-z0-9_]{3,32}, unique; used for exact-match lookup only (sharing.md §5)
    pub email: Option<String>,                  // from a verified provider claim; used for notices and exact-match lookup; never shown to others
    pub created_at: Timestamp,
    pub state: AccountState,
}

pub enum AccountState { Active, Suspended { reason: SuspendReason }, Deleted }

/// The key of a sign-in method.
pub enum IdentityKey {
    Oidc { issuer: String, subject: String },   // the `iss` and `sub` claims of a verified ID token
    Passkey { credential_id: Vec<u8> },         // the WebAuthn credential id
}
```

## 3. Sign-in

### 3.1 OpenID Connect

The client starts the authorization code flow with PKCE (`S256`), a `state` value and a `nonce`, both 128-bit random, held by the
boundary (the browser page in session storage of the `auth.html` carve-out, ADR-1608; the desktop application in memory, with the
loopback redirect of RFC 8252 and the system browser). The provider redirects to `auth.html` (browser) or to the loopback listener
(desktop), which posts `code`, `state` and the PKCE verifier to the service.

**Service table: account.oidc_callback.** Payload `{ issuer: String, code: String, verifier: String, nonce: String }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ svc.issuer_allowed(Issuer)` | `err:auth.issuer_not_allowed` | `REQ-SVC-001` |
| 2 | `svc.token_exchange(Issuer, Code, Verifier) == Failed()` | `err:auth.code_invalid` | `REQ-SVC-001` |
| 3 | `\+ svc.id_token_valid(Issuer, Nonce, Now)` | `err:auth.id_token_invalid` | `REQ-SVC-001` |
| 4 | `svc.identity_account(State, Issuer) == Some(A) and svc.account_suspended(State, A)` | `err:account.suspended` | `REQ-SVC-002` |
| 5 | `svc.identity_account(State, Issuer) == Some(A)` | `ok(svc.with_session(State, A, Entropy, Now), svc.session_result(A, Entropy), [Audit(svc.audit_sign_in(A, Issuer, Now))])` | `REQ-SVC-001` |
| 6 | `svc.principal_account(Principal) == Some(A)` | `ok(svc.with_identity(State, A, Issuer), svc.link_result(A), [Audit(svc.audit_identity_linked(A, Issuer, Now))])` | `REQ-SVC-003` |
| 7 | `true` | `ok(svc.with_new_account(State, Issuer, Entropy, Now), svc.session_result(svc.new_actor(State, Entropy), Entropy), [Audit(svc.audit_account_created(State, Entropy, Now))])` | `REQ-SVC-001`, `REQ-SVC-002` |

`svc.token_exchange` is performed by the shell before the step and its outcome is passed in (the step reads no network).
`svc.id_token_valid` holds when the ID token's signature verifies against the issuer's published keys (fetched by the shell,
cached at most `limit.svc_jwks_cache_ms`), `iss` equals `Issuer`, `aud` equals the service's client id, `nonce` equals `Nonce`,
`exp` is after `Now` and `iat` is at most `limit.svc_id_token_age_ms` before `Now`. Row 6 is "link another identity" for a
signed-in caller; row 7 creates an account, with `display_name` from the token's `name` claim (or "New user") and `email` only
when the token's `email_verified` is true.

### 3.2 Passkeys

Registration and sign-in follow WebAuthn Level 3 with the relying-party id equal to the service's registrable domain,
`userVerification = "required"`, resident keys (`residentKey = "required"`), and challenges of 256 random bits valid for
`limit.svc_challenge_ttl_ms`, single use. The wasm module calls `navigator.credentials` through `web-sys` from `index.html`
(ADR-1608); the desktop application uses the platform authenticator API of its operating system.

**Service table: account.passkey_sign_in.** Payload `{ credential_id: Vec<u8>, assertion: WebAuthnAssertion, challenge: ChallengeId }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ svc.challenge_live(State, Challenge, Now)` | `err:auth.challenge_invalid` | `REQ-SVC-001` |
| 2 | `svc.passkey_account(State, CredentialId) == None()` | `err:auth.unknown_credential` | `REQ-SVC-001` |
| 3 | `\+ svc.assertion_valid(State, CredentialId, Assertion, Challenge)` | `err:auth.assertion_invalid` | `REQ-SVC-001` |
| 4 | `svc.sign_count_regressed(State, CredentialId, Assertion)` | `err:auth.assertion_invalid` | `REQ-SVC-001` |
| 5 | `svc.account_suspended(State, svc.passkey_owner(State, CredentialId))` | `err:account.suspended` | `REQ-SVC-002` |
| 6 | `true` | `ok(svc.with_session(svc.challenge_spent(State, Challenge), svc.passkey_owner(State, CredentialId), Entropy, Now), svc.session_result(svc.passkey_owner(State, CredentialId), Entropy), [Audit(svc.audit_sign_in_passkey(State, CredentialId, Now))])` | `REQ-SVC-001` |

Registration of a passkey is allowed for a signed-in account (adding a method) and at account creation right after an OpenID
Connect sign-in. An account created with a passkey alone is allowed: the passkey is then its one method (A4).

## 4. Sessions and tokens

| Token | Holder | Lifetime | Rotation | Revocation |
|---|---|---|---|---|
| Browser session cookie | the browser page; `HttpOnly`, `Secure`, `SameSite=Strict`, `__Host-` prefix, path `/` | `limit.svc_session_idle_ms` idle, `limit.svc_session_max_ms` absolute | a new value at every sign-in and every privilege change | sign-out, account deletion, suspension, "sign out everywhere" |
| Desktop access token | the desktop application's boundary, in memory | `limit.svc_access_token_ms` | renewed with the refresh token | as above |
| Desktop refresh token | the desktop boundary, in the operating system's credential store | `limit.svc_refresh_token_ms` | single use: each use returns a new one; a reused refresh token revokes its whole family (`err:auth.refresh_reused`) | as above |
| Room ticket | the client, for one `Join` | `limit.svc_room_ticket_ms`, single use | none | expiry |

The core never sees a token (ADR-1601 item 6). A request's `Principal` is the account of a valid, unexpired, unrevoked token; any
other token state gives `Anonymous` for the endpoints that allow it and `err:auth.session_invalid` (HTTP 401) for the rest.

## 5. Replicas

### type:ReplicaRecord

- **Owner:** SVC

```rust
pub struct ReplicaRecord {
    pub account: ActorId,               // the account the replica is registered to; Service for room-owned replicas
    pub project: Id<Project>,           // a replica is registered per project
    pub registered_at: Timestamp,
}
```

A replica is registered when a room assigns it (`collaboration/index.md` §5.2) or when a client asks to push revisions it made
with a new replica (`sync.md` §4, row 3). A replica is never registered to two accounts. The room's own replica for `system`
allocations is registered to `Service`.

## 6. Recovery and deletion

- **Recovery.** A person who lost one method signs in with another linked identity or passkey. An account with no usable method
  cannot be recovered by the service; the sign-in page says so when methods are added (the interface asks for a second method
  after account creation and shows the count of methods on the account page).
- **Deletion.** `account.delete` with `confirmed = true`: refused with `err:account.owns_projects` while the account owns a
  project that is not deleted, unless the payload's `delete_owned = true`, which soft-deletes each owned project (ADR-1606). On
  success: every session and token of the account is revoked, every share whose grantee is the account is deleted (rooms close its
  connections), group memberships and friendships are removed, the `Account` row and its identities are deleted, and the
  account's actor id stays in history (A6). The audit records of shared projects keep the actor id.

**Service table: account.delete.** Payload `{ confirmed: bool, delete_owned: bool }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `svc.principal_account(Principal) == None()` | `err:auth.session_invalid` | `REQ-SVC-004` |
| 2 | `Confirmed == false` | `err:account.confirmation_required` | `REQ-SVC-004` |
| 3 | `DeleteOwned == false and svc.owns_live_projects(State, Principal)` | `err:account.owns_projects` | `REQ-SVC-004` |
| 4 | `true` | `ok(svc.account_deleted(State, Principal, Now), svc.account_deleted_result(State, Principal), array.concat([CloseConnections(svc.actor_of(Principal), None(), AccountDeleted())], svc.delete_owned_effects(State, Principal, Now)))` | `REQ-SVC-004`, `REQ-SVC-005` |

## 7. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_jwks_cache_ms` | `3600000` | milliseconds | `REQ-SVC-001` |
| `limit.svc_id_token_age_ms` | `600000` | milliseconds | `REQ-SVC-001` |
| `limit.svc_challenge_ttl_ms` | `300000` | milliseconds | `REQ-SVC-001` |
| `limit.svc_session_idle_ms` | `1209600000` | milliseconds (14 days) | `REQ-SVC-006` |
| `limit.svc_session_max_ms` | `7776000000` | milliseconds (90 days) | `REQ-SVC-006` |
| `limit.svc_access_token_ms` | `900000` | milliseconds | `REQ-SVC-006` |
| `limit.svc_refresh_token_ms` | `2592000000` | milliseconds (30 days) | `REQ-SVC-006` |
| `limit.svc_room_ticket_ms` | `60000` | milliseconds | `REQ-SVC-006` |
| `limit.svc_identities_max` | `16` | sign-in methods per account | `REQ-SVC-003` |
