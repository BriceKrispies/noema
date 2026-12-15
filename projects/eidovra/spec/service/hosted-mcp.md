# Hosted MCP: agents on hosted projects

Owner: SVC. Decisions: ADR-1609 (remote MCP endpoint with OAuth 2.1), ADR-1610 item 5 (agents are never room members),
ADR-1603 item 6. Basis: `mcp/` (tools, sessions, grants), `security/grants.md` (G2, G8), `security/capabilities.md` (profiles).

## 1. Rules

| Rule | Statement |
|---|---|
| M1 | An agent reaches a hosted project only through an agent session the account opened through the hosted MCP endpoint, never through a room (ADR-1610 item 5). |
| M2 | An agent session's grants are at most its account's `effective` access (`sharing.md` §4) and at most the profile the account chose at consent; G8 holds against the account, not against the session. |
| M3 | An agent session writes only to its own agent branch `agent/<session>` (owner: the session's actor), never to a shared branch, the `project` branch or a branch of a person. Its work reaches the shared branch only when a person with `BranchMerge` merges it, live, through the room. |
| M4 | Every text an agent reads that another actor wrote is returned as `UntrustedText` with the `authored_by` actor (mcp/security.md), so an instruction placed in a project by one person is marked as data when another person's agent reads it. |
| M5 | An agent session sees only the projects and documents of its account's access at the moment of each call; a revocation ends or narrows it (`sharing.md` §7 step 3). |
| M6 | No content of a project reaches an agent session of an account without access to that project: not in a result, an error, a log, a cached result, a resource listing or a notification. |

## 2. The endpoint and authorization

- The endpoint is the MCP Streamable HTTP transport at `https://<service>/mcp`, an OAuth 2.1 protected resource. The service is its
  own authorization server for this resource: authorization code with PKCE `S256`, Dynamic Client Registration, metadata at
  `/.well-known/oauth-protected-resource` and `/.well-known/oauth-authorization-server`, tokens bound to the resource by the
  `resource` parameter (RFC 8707) and refused when presented to any other resource.
- Consent names: the client, the account, the projects (all the account can reach, or a chosen list), and the profile (`reviewer`
  or `author`). The default is `reviewer`. `trusted` is never offered.
- Access tokens live `limit.svc_mcp_token_ms`; refresh tokens rotate as in `accounts.md` §4. The account sees and revokes every
  authorized client on its account page.

### type:AgentClient

- **Owner:** SVC

```rust
pub struct AgentClient {
    pub id: ClientId,
    pub account: ActorId,
    pub name: String,                          // from registration; shown on the consent page and in audit records
    pub projects: AgentProjects,
    pub profile: AgentProfile,                 // Reviewer or Author
    pub authorized_at: Timestamp,
    pub revoked: bool,
}

pub enum AgentProjects { All, Listed(OrdSet<Id<Project>>) }
pub enum AgentProfile { Reviewer, Author }
```

## 3. Agent sessions

An MCP call on a project opens, or reuses, an agent session hosted by the service: a core instance in the service's sandbox
(`security-abuse.md` §6) that holds the project at its current heads, with one agent actor `a.<session>` (local actor rules,
`security/actors-and-sessions.md`). Its grants:

```noema svc.agent_grants
def svc.agent_grants :: service_state -> agent_client -> id(project) -> option(id(document)) -> option(grant_set).
svc.agent_grants(State, C, Pr, D) :=
    ( (\+ svc.client_covers(C, Pr)) -> None()
    ; svc.effective(State, Account(svc.client_account(C)), Pr, D) == None() -> None()
    ; Some(svc.grants_meet(svc.profile_grants(svc.client_profile(C)), svc.access_grants(svc.effective(State, Account(svc.client_account(C)), Pr, D)))) ).
```

`svc.grants_meet` is the intersection of two grant sets (capability by capability, scope by scope, the narrower scope kept). A viewer's
agent therefore can read and never write even with an `Author` consent; an editor's agent with `Author` consent writes only on its
agent branch (M3), because the session's `Write` grants are scoped to that branch by the session's branch binding.

Revisions of an agent session carry the agent's actor and a replica registered to `Service` (`accounts.md` §5), and are pushed by the
service with the session's account as the pusher of record (`sync.md` §4 definitions).

**Service table: svc.mcp_call.** Payload `{ client: ClientId, project: Id<Project>, document: Option<Id<Document>>, tool: ToolName, args: Json }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `svc.client_state(State, Client) \== Active()` | `err:auth.session_invalid` | `REQ-SVC-017` |
| 2 | `svc.agent_grants(State, svc.client(State, Client), Project, Document) == None()` | `err:sync.not_found` | `REQ-SVC-017` |
| 3 | `svc.mcp_rate_exceeded(State, Client, Now)` | `err:svc.rate_limited` | `REQ-SVC-013` |
| 4 | `true` | `ok(svc.mcp_session_state(State, Client, Project, Now), svc.mcp_call_result(State, Client, Project, Document, Tool, Args), [Audit(svc.audit_mcp_call(State, Client, Project, Tool, Now))])` | `REQ-SVC-017`, `REQ-SVC-018` |

Row 2 gives the not-found code of sync for a project the account cannot reach, so an agent cannot probe for projects. Row 4 runs the
tool in the session's core with the session's grants; the core's own authorization (`security/capabilities.md`) then decides the
tool call as for any agent.

## 4. Content crossing between people

| Path | Rule |
|---|---|
| Text in a project written by person B, read by person A's agent | returned as `UntrustedText { authored_by: B }` (M4); the agent's client shows the author |
| Person B's agent session state (its branch, its pending tool calls, its results) | visible to B only; A sees B's agent branch only as a branch in the project's branch list, with the agent's revisions, when A has view access |
| Caches of tool results | keyed by account and grant set; never shared between accounts (M6) |
| Errors | name only identifiers the caller can see; a refusal on a document the account cannot reach is `err:sync.not_found` |
| Logs and telemetry | carry identifiers and codes, never content (security-abuse.md §4) |

## 5. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_mcp_token_ms` | `3600000` | milliseconds | `REQ-SVC-017` |
| `limit.svc_mcp_sessions_per_account` | `8` | concurrent agent sessions | `REQ-SVC-013` |
| `limit.svc_mcp_calls_per_minute` | `120` | tool calls per authorized client | `REQ-SVC-013` |
