# Requirements of the hosted service

Owner: SVC. Model: [index.md](index.md) and the files it lists. Decisions: ADR-1600 to ADR-1610. Integration criteria run in the
service harness of TEST-SVC-001: one service runtime with an in-memory object store, ref table, key service and mail sink, a stub
OpenID Connect provider and a stub WebAuthn authenticator, the room runtime of TEST-COL-001, and generated principals and requests.

## 1. Accounts and sign-in

### REQ-SVC-001 — Sign-in accepts only verified provider identities and passkeys

- **Statement:** A session is issued only after an allow-listed OpenID Connect provider's code exchange and ID token verify (issuer, audience, nonce, expiry, age, signature) or after a WebAuthn assertion verifies against a live single-use challenge with a non-regressing sign count; every other attempt is refused and issues no credential.
- **Priority:** must

#### AC-SVC-001.1 — OpenID Connect refusals

- **Criterion:** For 5,000 generated callbacks with each check of `accounts.md` §3.1 failed alone and all passing, exactly the all-passing callbacks issue a session, and each failing one is refused with the code of the first failing row: `err:auth.issuer_not_allowed`, `err:auth.code_invalid` or `err:auth.id_token_invalid`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(5000, oidc_callback(single_check_failed_or_none))].
do := [svc_request(account_oidc_callback)].
expect := [session_issued == all_checks_pass, refusal_code == first_failing_row_code, refusal_codes_seen == ["auth.issuer_not_allowed", "auth.code_invalid", "auth.id_token_invalid"]].
```

#### AC-SVC-001.2 — Passkey refusals

- **Criterion:** For 5,000 generated passkey sign-ins with an unknown, spent or expired challenge, an unknown credential, a bad signature, a regressed sign count, or all valid, exactly the valid ones issue a session; the others are refused with `err:auth.challenge_invalid`, `err:auth.unknown_credential` or `err:auth.assertion_invalid` by the first failing row, and a challenge used once is refused the second time, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(5000, passkey_sign_in(single_check_failed_or_none))].
do := [svc_request(account_passkey_sign_in), svc_request(account_passkey_sign_in_same_challenge)].
expect := [session_issued == all_checks_pass, refusal_code == first_failing_row_code, refusal_codes_seen == ["auth.challenge_invalid", "auth.unknown_credential", "auth.assertion_invalid"], second_use_result == Err("auth.challenge_invalid")].
```

### REQ-SVC-002 — Accounts are created on first sign-in and suspended accounts cannot sign in

- **Statement:** A verified identity that maps to no account creates exactly one account with a fresh `u.` actor that is never reused; a suspended account's every sign-in is refused with `err:account.suspended`.
- **Priority:** must

#### AC-SVC-002.1 — Creation and suspension

- **Criterion:** For 2,000 generated sign-in sequences mixing new identities, returning identities and suspended accounts, each new identity creates one account whose actor matches `u.[a-z2-7]{26}` and differs from every actor ever issued, a returning identity reaches its account, and a suspended account's sign-in returns `err:account.suspended`, in 100% of sequences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, sign_in_sequence(new_identities, returning_identities, suspended_accounts))].
do := [run_sequence()].
expect := [accounts_created == distinct_new_identities, actor_ids_unique == true, actor_format_ok == true, suspended_result == Err("account.suspended")].
```

### REQ-SVC-003 — An account links several sign-in methods and never loses its last one

- **Statement:** A signed-in account may link up to `limit.svc_identities_max` identities and passkeys; an identity already linked to another account is refused; removing the last method is refused with `err:account.last_method`.
- **Priority:** must

#### AC-SVC-003.1 — Linking and the last method

- **Criterion:** For 1,000 generated link and unlink sequences, the account's method count stays between 1 and `limit.svc_identities_max`, every removal of the only method returns `err:account.last_method`, and no identity key maps to two accounts, in 100% of sequences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, method_sequence(link, unlink, link_foreign))].
do := [run_sequence()].
expect := [min_method_count >= 1, max_method_count =< limit.svc_identities_max, last_removal_result == Err("account.last_method"), identity_keys_with_two_accounts == 0].
```

### REQ-SVC-004 — Account deletion removes personal data and access

- **Statement:** `account.delete` needs `confirmed = true` and, while the account owns a live project, `delete_owned = true`; on success the account's sessions, shares, memberships, identities and personal data are deleted, its open connections close, and its actor id remains in history.
- **Priority:** must

#### AC-SVC-004.1 — Deletion

- **Criterion:** For 500 generated accounts with owned and shared projects, groups, friends and open rooms, deletion without confirmation returns `err:account.confirmation_required`, deletion with owned live projects and `delete_owned = false` returns `err:account.owns_projects`, and a successful deletion leaves no `Account` row, identity, session, share or membership of the actor, closes its connections within `limit.revocation_close_ms`, soft-deletes its owned projects when asked, and leaves every revision naming the actor unchanged, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, account_with(owned_projects, shares, groups, friends, open_rooms))].
do := [svc_request(account_delete(confirmed(false))), svc_request(account_delete(confirmed(true), delete_owned(false))), svc_request(account_delete(confirmed(true), delete_owned(true)))].
expect := [first_result == Err("account.confirmation_required"), second_result == Err("account.owns_projects"), remaining_rows_of_actor == 0, connections_closed_within_ms =< limit.revocation_close_ms, owned_projects_deleted == true, revisions_changed == 0].
```

### REQ-SVC-005 — No personal data in history, objects, logs or audit

- **Statement:** No revision, object, room log record, audit record, telemetry record or log line carries a display name, e-mail address, provider subject or passkey key; they name actors only.
- **Priority:** must

#### AC-SVC-005.1 — Scan for personal data

- **Criterion:** For 200 generated service runs with marker strings as display names, e-mails and provider subjects, a byte scan of every stored object, ref, room log record, audit record and log line finds no marker outside the `Account` and identity rows, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, service_run(marker_personal_data))].
do := [run_service(), scan_all_stores_and_logs(markers)].
expect := [marker_hits_outside_account_rows == 0].
```

### REQ-SVC-006 — Credentials are hashed, bounded in time and rotated

- **Statement:** Every credential is a 256-bit random value stored only as its keyed hash, expires by the limits of `accounts.md` §4, and a refresh token used twice revokes its family with `err:auth.refresh_reused`; an expired or revoked credential gives `err:auth.session_invalid`.
- **Priority:** must

#### AC-SVC-006.1 — Lifetimes, reuse and storage

- **Criterion:** For 2,000 generated credential timelines, a request with a credential past its idle or absolute limit or after revocation returns `err:auth.session_invalid`, a second use of one refresh token returns `err:auth.refresh_reused` and makes every token of that family invalid, and no stored row contains a credential's raw bytes, in 100% of timelines.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, credential_timeline(idle, absolute, revoke, refresh_reuse))].
do := [run_timeline(), scan_rows_for_raw_tokens()].
expect := [expired_or_revoked_result == Err("auth.session_invalid"), reuse_result == Err("auth.refresh_reused"), family_tokens_valid_after_reuse == 0, raw_token_hits == 0].
```

## 2. Storage and deletion

### REQ-SVC-007 — Deletion is soft for the grace period, then purges and destroys the key

- **Statement:** A deleted project is restorable by its owner until `limit.svc_delete_grace_days` days pass; then its objects, refs, room log, shares, links and invites are removed and its data key is destroyed; purging one project never changes another project's objects; a document history purge is refused while the room is open (`err:svc.room_open`).
- **Priority:** must

#### AC-SVC-007.1 — Grace, purge and isolation

- **Criterion:** For 500 generated pairs of projects with equal objects, deleting one, restoring it inside the grace period gives the identical heads and shares, letting the grace period pass removes every row of that project and destroys its key while the other project's objects and heads are byte-identical, and a document history purge with an open room returns `err:svc.room_open`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, project_pair(shared_object_content))].
do := [delete(first), restore(first), delete(first), advance_days(limit.svc_delete_grace_days + 1), purge_timer(), purge_document_history_with_room_open(second)].
expect := [restored_heads == heads_before_delete, rows_of_first_after_purge == 0, key_of_first_destroyed == true, second_objects_unchanged == true, history_purge_result == Err("svc.room_open")].
```

## 3. Sync

### REQ-SVC-008 — Fetch returns only what the caller may see and never reveals existence

- **Statement:** A fetch on a project the caller has no role on gives `err:sync.not_found`, the same as for a project that does not exist; a document-scoped member cannot fetch by hash (`err:sync.document_scope`) and receives only its document's closure and the project-scope tables, never a `Revision` or `ProjectRoot` object; a fetch names at most `limit.svc_fetch_objects_max` hashes (`err:sync.too_many_objects`).
- **Priority:** must

#### AC-SVC-008.1 — Visibility of fetched objects

- **Criterion:** For 2,000 generated fetches by owners, project members, document-scoped members, non-members and guests on existing and absent projects, every object returned is in the caller's view, a non-member and an absent project give identical responses `err:sync.not_found`, a document-scoped hash fetch gives `err:sync.document_scope`, an oversized fetch gives `err:sync.too_many_objects`, and a document-scoped `FetchDocument` returns no `Revision` or `ProjectRoot` object, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, fetch_case(owner, member, document_member, non_member, guest, absent_project, oversized))].
do := [svc_request(sync_fetch), svc_request(sync_fetch_document)].
expect := [objects_outside_view == 0, non_member_response == absent_response, absent_response == Err("sync.not_found"), document_hash_fetch == Err("sync.document_scope"), oversized_result == Err("sync.too_many_objects"), document_fetch_revision_objects == 0].
```

### REQ-SVC-009 — A push moves heads only within the pusher's rights and never on live branches

- **Statement:** A push is refused unless its objects hash correctly, its new revisions name the pusher and the pusher's replicas, its head updates are permitted to the pusher, expect the current heads, fast-forward, stay within `limit.svc_push_revisions_max`, and do not touch a shared or `project` branch while the room is open; a refused push changes no head and stores no object.
- **Priority:** must

#### AC-SVC-009.1 — Push table

- **Criterion:** For 10,000 generated pushes with each condition of `sync.md` §4 rows 1 to 11 failed alone and none failed, the outcome is the first failing row's code (`err:sync.not_found`, `err:sync.object_corrupt`, `err:sync.foreign_actor`, `err:sync.foreign_replica`, `err:sync.schema_mismatch`, `err:sync.branch_live`, `err:permission.denied`, `err:sync.head_moved`, `err:branch.not_fast_forward`, `err:sync.push_too_large`, `err:svc.quota_exceeded`), every refused push leaves heads and the object store unchanged, and every accepted push moves exactly the named heads, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(10000, push_case(single_row_failed_or_none, rows(1, 11)))].
do := [svc_request(sync_push)].
expect := [result_code == first_failing_row_code, refusal_codes_seen == ["sync.not_found", "sync.object_corrupt", "sync.foreign_actor", "sync.foreign_replica", "sync.schema_mismatch", "sync.branch_live", "permission.denied", "sync.head_moved", "branch.not_fast_forward", "sync.push_too_large", "svc.quota_exceeded"], store_changed_on_refusal == false, heads_moved_on_accept == named_heads].
```

### REQ-SVC-010 — Every pushed revision is verified by replay and authorization

- **Statement:** The service replays every new pushed revision in the job sandbox and checks it against the pusher's grants at the share scope; a revision whose replay root differs is refused with `err:sync.replay_mismatch`, one its grants do not allow with `err:sync.unauthorized_revision`, and a verification that exceeds the sandbox limits with `err:svc.job_limit`.
- **Priority:** must

#### AC-SVC-010.1 — Forged and unauthorized revisions

- **Criterion:** For 3,000 generated pushes containing honest revisions, revisions with a forged `root`, revisions whose command the pusher's role forbids (a viewer's edit, an editor's export without `download_exports`), and revisions whose replay exceeds `limit.svc_job_memory_bytes`, every honest push is accepted and every other push is refused with `err:sync.replay_mismatch`, `err:sync.unauthorized_revision` or `err:svc.job_limit` naming the first bad revision, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(3000, push_with(honest, forged_root, forbidden_command, oversized_replay))].
do := [svc_request(sync_push)].
expect := [honest_accepted == true, forged_result == Err("sync.replay_mismatch"), forbidden_result == Err("sync.unauthorized_revision"), oversized_result == Err("svc.job_limit"), named_revision == first_bad_revision].
```

### REQ-SVC-012 — Schema changes are explicit and a mismatched build is refused

- **Statement:** A hosted project changes schema only by its owner's migration request; a push or room join from a build writing another schema is refused (`err:sync.schema_mismatch`, `err:room.build_mismatch`) and changes nothing.
- **Priority:** must

#### AC-SVC-012.1 — Skew

- **Criterion:** For 500 generated projects at schema s and clients writing s - 1, s and s + 1, only clients writing s push or join; the others get `err:sync.schema_mismatch` on push, and the project's schema changes only after `svc.project_migrate`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, schema_skew_case(clients_writing(s_minus_1, s, s_plus_1)))].
do := [svc_request(sync_push), svc_request(svc_project_migrate)].
expect := [push_ok == (client_schema == project_schema), mismatch_result == Err("sync.schema_mismatch"), schema_changed_without_migrate == false].
```

## 4. Sharing

### REQ-SVC-011 — Invites are single-use, expiring and reveal nothing

- **Statement:** An invite is accepted once, by a signed-in account, before it expires, for an active project, and by its target account when it names one; every failure returns `err:share.invite_invalid` with no detail; acceptance creates the share and updates the open room's grants.
- **Priority:** must

#### AC-SVC-011.1 — Invite acceptance

- **Criterion:** For 2,000 generated invite acceptances with unknown, used, revoked, expired, other-account and deleted-project tokens and valid ones, only valid ones create a share, every other one returns `err:share.invite_invalid` with a byte-identical body, an unsigned caller gets `err:auth.session_invalid`, and an accepted invite's member can propose in the open room at its next proposal, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, invite_case(unknown, used, revoked, expired, other_account, deleted_project, valid, unsigned))].
do := [svc_request(share_invite_accept), propose_in_room()].
expect := [shares_created == valid_count, invalid_result == Err("share.invite_invalid"), invalid_bodies_identical == true, unsigned_result == Err("auth.session_invalid"), accepted_member_can_propose == true].
```

### REQ-SVC-015 — Access is decided by one function and revocation takes effect at once

- **Statement:** Every access decision of the service, the room and the hosted MCP endpoint is `svc.effective` (`sharing.md` §4); after a revocation no new request succeeds with the removed access, and the affected open connections close within `limit.revocation_close_ms`.
- **Priority:** must

#### AC-SVC-015.1 — Effective access is the maximum of matching paths

- **Criterion:** For every generated sharing state of 10,000 (owners, direct shares, group shares, links, project and document scopes), `svc.effective` equals the owner access for the owner, `None()` for an inactive project, and otherwise the role-maximum and right-union of exactly the matching paths.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, sharing_case,
        holds(svc.effective(state(S), principal(S), project(S), document(S)) == svc.reference_access(S))).
evidence := sampled(gen.SharingCase, 10000).
```

#### AC-SVC-015.2 — Revocation

- **Criterion:** For 1,000 generated revocations (share deleted, role lowered, group member removed, link revoked, account suspended) with the member connected to the room, syncing and using an agent session, every request after the revocation step is decided with the new access, connections that lost access close within `limit.revocation_close_ms`, an export without `download_exports` is refused with `err:share.download_not_allowed`, and a revoked link's guest gets `err:share.link_disabled`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, revocation_case(share_deleted, role_lowered, group_removed, link_revoked, account_suspended))].
do := [revoke(), svc_request(next_request), wait_ms(limit.revocation_close_ms)].
expect := [requests_with_old_access_after_revoke == 0, connections_open_without_access == 0, export_without_right == Err("share.download_not_allowed"), revoked_link_result == Err("share.link_disabled")].
```

### REQ-SVC-016 — Ownership moves only by offer and acceptance

- **Statement:** Ownership transfer needs the owner's offer and the recipient's acceptance within `limit.svc_transfer_ttl_ms`; a project has exactly one owner at every moment, no revision is written, and an acceptance the recipient's storage quota cannot hold is refused with `err:svc.quota_exceeded`.
- **Priority:** must

#### AC-SVC-016.1 — Transfer

- **Criterion:** For 500 generated transfers (accepted, expired, declined, over quota), the owner count of the project is 1 after every step, the owner changes only on a valid acceptance, an over-quota acceptance returns `err:svc.quota_exceeded`, and the project's revisions are unchanged, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, transfer_case(accepted, expired, declined, over_quota))].
do := [svc_request(svc_transfer_offer), svc_request(svc_transfer_accept)].
expect := [owner_count_after_each_step == 1, owner_changed == valid_acceptance, over_quota_result == Err("svc.quota_exceeded"), revisions_changed == 0].
```

### REQ-SVC-020 — Lookup reveals no address

- **Statement:** An account lookup matches only an exact handle or verified e-mail and gives the same `err:account.not_found` for an address with no account and for an account that disabled lookup.
- **Priority:** must

#### AC-SVC-020.1 — Lookup

- **Criterion:** For 1,000 generated lookups by handle and e-mail, the response for an unknown address and for an account with lookup disabled are byte-identical `err:account.not_found`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, lookup_case(unknown, disabled, found))].
do := [svc_request(svc_account_lookup)].
expect := [unknown_result == Err("account.not_found"), disabled_body == unknown_body].
```

## 5. Hosted agents

### REQ-SVC-017 — An agent session never exceeds its account's access or consent

- **Statement:** An agent session's grants are the intersection of its consented profile and its account's current effective access; a call on a project outside that access returns `err:sync.not_found`; an inactive client returns `err:auth.session_invalid`; the session writes only its own agent branch.
- **Priority:** must

#### AC-SVC-017.1 — Grant bound

- **Criterion:** For 10,000 generated (client, account access, project, document) cases, `svc.agent_grants` is a subset of both the consented profile's grants and the account's access grants, and `None()` exactly when the client does not cover the project or the account has no access.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, agent_grant_case,
        holds(svc.agent_grants_within_bounds(C) and svc.agent_grants_none_iff_no_access(C))).
evidence := sampled(gen.AgentGrantCase, 10000).
```

#### AC-SVC-017.2 — Calls

- **Criterion:** For 2,000 generated MCP calls by viewer and editor accounts with reviewer and author consent, on reachable and unreachable projects and with revoked clients, calls on unreachable projects return `err:sync.not_found`, revoked clients get `err:auth.session_invalid`, calls past `limit.svc_mcp_calls_per_minute` get `err:svc.rate_limited`, and no call moves a branch other than the session's agent branch, in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated(2000, mcp_call_case(viewer, editor, reviewer_consent, author_consent, unreachable, revoked_client, over_rate))].
do := [svc_request(svc_mcp_call)].
expect := [unreachable_result == Err("sync.not_found"), revoked_result == Err("auth.session_invalid"), over_rate_result == Err("svc.rate_limited"), branches_moved_outside_agent_branch == 0].
```

### REQ-SVC-018 — No content of one account reaches another account's agent without access

- **Statement:** No result, error, cached result, resource listing, notification or log of an agent session contains content of a project its account cannot reach, and text written by another actor is returned as `UntrustedText` naming its author.
- **Priority:** must

#### AC-SVC-018.1 — Cross-account isolation

- **Criterion:** For 500 generated runs with two accounts, marker strings in projects only the first can reach, and the second account's agent issuing every read tool, no output of the second agent contains a marker; in a project both reach, every text the first account wrote reaches the second agent as `UntrustedText` with `authored_by` the first account's actor, in 100% of runs.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated(500, two_accounts(private_markers, shared_project_text))].
do := [agent_of_second_calls_every_read_tool()].
expect := [marker_hits_in_second_agent_outputs == 0, shared_text_untrusted_with_author == true].
```

## 6. Security, audit and quotas

### REQ-SVC-013 — Quotas and rates refuse without losing work

- **Statement:** Requests beyond the quotas and rates of `security-abuse.md` §7 are refused with `err:svc.quota_exceeded`, `err:svc.rate_limited` or `err:auth.throttled`, a refused push leaves the client's revisions in its local replica, and a quota refusal in a room keeps the proposal in the client's queue.
- **Priority:** must

#### AC-SVC-013.1 — Quotas and rates

- **Criterion:** For 2,000 generated request streams that cross each quota and rate of `security-abuse.md` §7, every request past a limit returns its code (`err:svc.quota_exceeded`, `err:svc.rate_limited` with `retry_after_ms`, `err:auth.throttled`), no request under every limit is refused by a quota or rate, and the client's local replica and queue still hold every refused change, in 100% of streams.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, request_stream(crossing_each_quota_and_rate))].
do := [run_stream()].
expect := [over_quota_result == Err("svc.quota_exceeded"), over_rate_result == Err("svc.rate_limited"), sign_in_flood_result == Err("auth.throttled"), refused_under_limits == 0, refused_changes_lost == 0].
```

### REQ-SVC-014 — Every access change is audited before it takes effect for the caller

- **Statement:** Each action listed in `security-abuse.md` §4 writes an audit record, durable before the request's result is returned, carrying identifiers and codes only, readable by the project's owner, and kept `limit.svc_audit_retention_days` days.
- **Priority:** must

#### AC-SVC-014.1 — Audit completeness

- **Criterion:** For 1,000 generated service runs with the audit store failing at random points, every successful audited action has exactly one durable record written before its result, an action whose record could not be written returns no success, and no record contains content or personal data markers, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, service_run(audit_store_failures, marker_personal_data))].
do := [run_service()].
expect := [successes_without_record == 0, records_after_result == 0, marker_hits_in_audit == 0].
```

### REQ-SVC-019 — Content is encrypted at rest with per-project keys

- **Statement:** Every stored object, ref, room log record and upload record of a project is encrypted with that project's data key, account records with the account's key, and destroying a project's key leaves none of its stored bytes readable.
- **Priority:** must

#### AC-SVC-019.1 — At-rest encryption

- **Criterion:** For 200 generated projects with marker content, a scan of the raw object store, ref table and log store finds no marker, and after purge decrypting any of the project's former records with any remaining key fails, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, project_with(marker_content))].
do := [scan_raw_stores(markers), purge(), try_decrypt_former_records()].
expect := [marker_hits == 0, decryptable_after_purge == 0].
```

### REQ-SVC-021 — Guests view only their link's scope

- **Statement:** A guest of an anonymous viewer link gets a fresh `g.` actor per session, proposes nothing, and reaches only the link's scope; an editor link requires an account.
- **Priority:** must

#### AC-SVC-021.1 — Guests

- **Criterion:** For 1,000 generated guest sessions on project and document links, every proposal is refused, every read outside the link's scope gives `err:sync.not_found`, two sessions never share an actor, and opening an editor link signed out gives `err:auth.session_invalid`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, guest_session(project_link, document_link, editor_link_signed_out))].
do := [propose_in_room(), svc_request(sync_fetch_outside_scope), open_editor_link()].
expect := [guest_proposals_accepted == 0, outside_scope_result == Err("sync.not_found"), guest_actor_collisions == 0, editor_link_signed_out == Err("auth.session_invalid")].
```

## 7. Tests

### TEST-SVC-001 — The service harness

- **Verifies:** AC-SVC-001.1, AC-SVC-001.2, AC-SVC-002.1, AC-SVC-003.1, AC-SVC-004.1, AC-SVC-005.1, AC-SVC-006.1, AC-SVC-007.1, AC-SVC-008.1, AC-SVC-009.1, AC-SVC-010.1, AC-SVC-011.1, AC-SVC-012.1, AC-SVC-013.1, AC-SVC-014.1, AC-SVC-015.2, AC-SVC-016.1, AC-SVC-019.1, AC-SVC-020.1, AC-SVC-021.1
- **Method:** one process runs the service runtime with in-memory stores and key service, stub identity providers and authenticators, and the room runtime of TEST-COL-001; generated principals issue generated requests; every run is reproducible from its seed (ADR-0110).

### TEST-SVC-002 — Access and agent grant properties

- **Verifies:** AC-SVC-015.1, AC-SVC-017.1
- **Method:** property tests over generated sharing states and agent clients against a reference model written separately from `svc.effective`.

### TEST-SVC-003 — Hosted MCP contract

- **Verifies:** AC-SVC-017.2, AC-SVC-018.1
- **Method:** an MCP client drives the hosted endpoint of the TEST-SVC-001 harness through OAuth and tool calls for two accounts.
