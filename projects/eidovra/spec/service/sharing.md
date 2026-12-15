# Sharing: roles, rights, friends and groups, invites, links, revocation and ownership

Owner: SVC. Decisions: ADR-1605 (sharing unit project and document; two download rights; no recall), ADR-1610 (the `editor`
profile; members are explicit-grant actors), ADR-1601 (actors). Basis: `security/capabilities.md` (grants, scopes, profiles),
`security/grants.md` (G2: agents never grant; G8: a child never exceeds its opener).

## 1. Rules

| Rule | Statement |
|---|---|
| S1 | Every right a person has on a project comes from exactly one of: owning it, a share to their account, a share to a group they belong to, or the link they opened. `effective` (§4) is the one function that combines them; nothing else decides access. |
| S2 | Only the owner creates, changes or removes shares, invites and links, and transfers ownership. An editor cannot grant (ADR-1610 item 6; G2 for agents). |
| S3 | A right is never wider at a document than at its project: a project share covers every document of the project, a document share covers one document. |
| S4 | Revocation takes effect for every new request at once and closes the member's open connections on the project within `limit.revocation_close_ms`; it never recalls copies already downloaded (ADR-1605 item 4). |
| S5 | The person-facing data of sharing (who has access, display names) is shown only to people with a role on the same project; e-mail addresses are never shown to other people. |
| S6 | Every change of access is an audit record of the project (security-abuse.md §4). |

## 2. Roles and rights

| Role | May | Core profile at the share's scope (§4) |
|---|---|---|
| `owner` | everything on the project: edit, merge and promote, history rewrite through the service, share, transfer, delete, restore, both downloads | `editor` plus `BranchMerge` and `BranchPromote`; owner-only actions are performed by the service as `Host` (ADR-1610 item 6) |
| `editor` | edit live and on own branches, undo own changes, create own branches; merge into shared branches only when the share has `merge = true` | `editor` (plus `BranchMerge` when `merge = true`) |
| `viewer` | view the current state, history and presence; no proposal | `reviewer` |

Independent rights on a share (ADR-1605 item 3):

| Right | Default for `editor` | Default for `viewer` | Gives |
|---|---|---|---|
| `download_exports` | `true` | `false` | `Write(export)` at the share's scope; the export commands and server exports |
| `download_full` | `false` | `false` | `project.export` and the pack download through the service; a persistent local replica (`sync.md` §5) |

A link's role is `viewer` or `editor` (§6.2). The owner always holds both download rights.

## 3. Types

### type:Share

- **Owner:** SVC

```rust
pub struct Share {
    pub id: ShareId,
    pub project: Id<Project>,
    pub scope: ShareScope,
    pub grantee: Grantee,
    pub role: ShareRole,                   // Editor or Viewer; ownership is ProjectRecord.owner, never a share
    pub download_exports: bool,
    pub download_full: bool,
    pub merge: bool,                       // editors only: BranchMerge on shared branches
    pub granted_by: ActorId,
    pub created_at: Timestamp,
}

pub enum ShareScope { Project, Document(Id<Document>) }
pub enum Grantee { Account(ActorId), Group(GroupId) }
pub enum ShareRole { Editor, Viewer }
```

A document-scoped member also reads the project-scope tables the document uses (palettes, materials and the other tables of
`persistence/history-undo.md` §2.1) read-only, because the document cannot be shown without them; it does not see other documents,
their names, the project's history or the member list beyond the people with access to its document (`collaboration/index.md` §10.2).

## 4. Effective access and the core grants

`effective(P, Project, Document) -> Option<Access>` is the one access function (S1):

```noema svc.effective
def svc.effective :: service_state -> principal -> id(project) -> option(id(document)) -> option(svc.access).
svc.effective(State, P, Pr, D) :=
    ( (\+ svc.project_active(State, Pr)) -> None()
    ; svc.is_owner(State, P, Pr) -> Some(svc.owner_access())
    ; svc.max_access(array.concat(array.concat(svc.direct_shares(State, P, Pr, D), svc.group_shares(State, P, Pr, D)), svc.link_access(State, P, Pr, D))) ).
```

`svc.max_access` combines matching shares by taking the higher role (`editor` over `viewer`) and the union of the rights (`download_exports`,
`download_full`, `merge`); it is `None()` for an empty list. A share matches `(Pr, D)` when its project is `Pr` and its scope is `Project` or
`Document(D)`; with `D = None()` only `Project` shares match.

**Grants in a room and in verification.** When an account joins a room or its push is verified, the service installs, as `Host`, one
permission entry for its actor (`cmd:permission.apply_profile`): the profile of its role (§2) at `Project(p)` for a project-scoped
access, or at `Document(d)` for each document `d` of its document-scoped accesses, plus `Write(export)` at the same scope when
`download_exports` holds and `Write(project)` at `Project(p)` when `download_full` holds (ADR-1610 item 4). The trust is `Agent`
(ADR-1610 item 1). A change of `effective` re-installs the entry in the room before the room's next input (`collaboration/index.md`
§10.1).

**On the member's own client.** The client's actor keeps local `Human` trust for its own interface (ADR-1601 item 4). For a hosted
project the client's edge refuses `export.*` without `download_exports` and `project.export` without `download_full` with
`err:share.download_not_allowed`, the same decision the service takes for server exports; the interface hides those actions.

## 5. Friends and groups

- **Lookup.** An account is found only by exact handle or exact verified e-mail (`svc.account_lookup`), returning the actor and
  display name; a lookup by e-mail never confirms an address that has no account in a way distinguishable from one whose owner
  disabled lookup (both give `err:account.not_found`). Lookups are rate-limited (`limit.svc_lookups_per_hour`).
- **Friends.** `svc.friend_request { to }` records a request; `svc.friend_accept { from }` makes the friendship (stored as an
  unordered pair); either side removes it. Friendship gives no access to anything: it only lists people in the share dialog and shows
  their display names.
- **Groups.** A group has one owner, admins and members. Only the owner and admins add or remove members. A share to a group gives its
  role to every member while they are members; removing a member revokes that path at once (S4) and is audited in every project
  shared with the group.

### type:Group

- **Owner:** SVC

```rust
pub struct Group {
    pub id: GroupId,
    pub name: String,                      // 1..=64 bytes NFC
    pub owner: ActorId,
    pub admins: OrdSet<ActorId>,
    pub members: OrdSet<ActorId>,          // owner and admins are members
    pub created_at: Timestamp,
}
```

## 6. Invites and links

### 6.1 Invites

### type:Invite

- **Owner:** SVC

```rust
pub struct Invite {
    pub id: InviteId,
    pub project: Id<Project>,
    pub scope: ShareScope,
    pub role: ShareRole,
    pub download_exports: bool,
    pub download_full: bool,
    pub to: InviteTarget,
    pub token_hash: TokenHash,             // BLAKE3 derive-key "eidovra.svc.invite.v1" of the 256-bit token
    pub expires_at: Timestamp,             // created_at + limit.svc_invite_ttl_ms
    pub state: InviteState,
    pub created_by: ActorId,
}

pub enum InviteTarget { Account(ActorId), Email(String) }   // the address is deleted when the invite leaves Pending
pub enum InviteState { Pending, Accepted { by: ActorId, at: Timestamp }, Revoked { at: Timestamp }, Expired }
```

The token travels only in the URL fragment of the invite link (`https://<service>/i#<token>`), so it never reaches a server log or a
referrer; the page posts it to the service in a request body.

**Service table: share.invite_accept.** Payload `{ token: [u8; 32] }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `svc.principal_account(Principal) == None()` | `err:auth.session_invalid` | `REQ-SVC-011` |
| 2 | `svc.invite_by_token(State, Token) == None()` | `err:share.invite_invalid` | `REQ-SVC-011` |
| 3 | `svc.invite_state(State, Token) \== Pending()` | `err:share.invite_invalid` | `REQ-SVC-011` |
| 4 | `svc.invite_expires(State, Token) =< Now` | `err:share.invite_invalid` | `REQ-SVC-011` |
| 5 | `svc.invite_for_other_account(State, Token, Principal)` | `err:share.invite_invalid` | `REQ-SVC-011` |
| 6 | `\+ svc.project_active(State, svc.invite_project(State, Token))` | `err:share.invite_invalid` | `REQ-SVC-011` |
| 7 | `true` | `ok(svc.invite_accepted(State, Token, Principal, Now), svc.share_result(State, Token, Principal), [RoomInput(svc.invite_project(State, Token), svc.grants_changed(Principal)), Audit(svc.audit_invite_accepted(State, Token, Principal, Now))])` | `REQ-SVC-011`, `REQ-SVC-015` |

Rows 2 to 6 return one code, so a token reveals nothing about why it failed. An `Email` invite may be accepted by any signed-in account
that has the token (the address is where the token was sent; possession of the token is the proof).

### 6.2 Links

### type:ShareLink

- **Owner:** SVC

```rust
pub struct ShareLink {
    pub id: LinkId,
    pub project: Id<Project>,
    pub scope: ShareScope,
    pub role: ShareRole,                   // Viewer by default; Editor only when the owner sets it, and then an account is required
    pub anonymous: bool,                   // Viewer links only: allow viewing without signing in, as a guest actor
    pub download_exports: bool,
    pub token_hash: TokenHash,             // "eidovra.svc.link.v1"
    pub expires_at: Option<Timestamp>,
    pub revoked: bool,
    pub created_by: ActorId,
}
```

- A link never carries `download_full`.
- Opening a viewer link without signing in, when `anonymous` holds, starts a guest session with a fresh `g.` actor (ADR-1601 item 1);
  a guest proposes nothing, has no friends or groups and appears in presence as "Guest".
- Opening an editor link requires an account and creates no share: the link is the access path, so revoking the link revokes everyone
  who used it.
- The token travels in the URL fragment, as for invites. Revoking a link or letting it expire closes every connection that used it
  (S4).

## 7. Revocation

Any of: deleting a share, lowering its role or rights, removing a member from a group, revoking a link or an invite, deleting or
suspending an account, transferring ownership away from a person who chose to leave. The step:

1. recomputes `effective` for every affected account and link session (S1);
2. sends `RoomInput` with the new grants (or the removal) to the project's room (`collaboration/index.md` §10.1);
3. sends `CloseConnections` for every account or link session that lost all access, and for every MCP agent session opened by an
   account whose new access is below the session's profile (`hosted-mcp.md` §3);
4. tells the client, on its next contact, to delete a local replica it may no longer keep (`sync.md` §5);
5. appends the audit record.

What was already downloaded stays downloaded (S4).

## 8. Ownership transfer

Two steps: `svc.transfer_offer { project, to }` by the owner, to an account that has a role on the project; `svc.transfer_accept
{ project }` by that account before `limit.svc_transfer_ttl_ms`. On accept, `ProjectRecord.owner` becomes the new owner and the
previous owner gets an `editor` share with both download rights, unless the offer said `leave = true`. No revision is written:
documents keep their `created_by` and history its actors. Quota usage moves to the new owner, and the accept is refused with
`err:svc.quota_exceeded` when the new owner's storage quota cannot hold the project.

## 9. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_invite_ttl_ms` | `604800000` | milliseconds (7 days) | `REQ-SVC-011` |
| `limit.svc_transfer_ttl_ms` | `604800000` | milliseconds (7 days) | `REQ-SVC-016` |
| `limit.svc_shares_per_project_max` | `500` | shares | `REQ-SVC-013` |
| `limit.svc_group_members_max` | `500` | members | `REQ-SVC-013` |
| `limit.svc_lookups_per_hour` | `60` | account lookups per account | `REQ-SVC-013` |
