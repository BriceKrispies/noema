# The hosted service

Owner: SVC. Decisions: ADR-1600 (scope and authority), ADR-1601 (accounts and actors), ADR-1602 (the sync effect), ADR-1604
(server-readable, encrypted at rest), ADR-1605 (sharing unit, download rights), ADR-1606 (deletion), ADR-1607 (schema cut-over),
ADR-1608 (browser product shape), ADR-1609 (hosted MCP), ADR-1610 (editor profile). Live rooms are `collaboration/`.

| File | Subject |
|---|---|
| [accounts.md](accounts.md) | accounts, actors, sign-in with OpenID Connect and passkeys, sessions and tokens, recovery, deletion |
| [storage.md](storage.md) | the service data model: projects, documents, objects, refs, room logs, uploads, deletion and purge |
| [sync.md](sync.md) | the `Sync` effect, fetch and push, verification of pushed history, live branches, version skew, local replicas |
| [sharing.md](sharing.md) | roles and rights, friends and groups, invites, links, role-to-grant mapping, revocation, ownership transfer |
| [hosted-mcp.md](hosted-mcp.md) | the remote MCP endpoint, OAuth, agent sessions bounded by roles, cross-user content |
| [security-abuse.md](security-abuse.md) | trust levels, the hosted page policy, the token inventory, encryption, audit, quotas, rate limits, abuse |
| [requirements.md](requirements.md) | REQ-SVC, AC-SVC, INV-SVC, TEST-SVC |
| [errors.md](errors.md) | `auth`, `account`, `share`, `sync`, `svc` codes |

## 1. The service runtime

The service has the same shape as the application (ADR-0003): a pure step function over a state, and a hand-written shell
that performs effects (ADR-0015, trusted boundary). Its operations are **service requests**, not core commands: they never enter
`AppState`, the command registry, the MCP tool list or the CLI, and an agent can never issue one (the hosted MCP endpoint exposes
only core tools, `hosted-mcp.md`).

```rust
pub struct ServiceEnvelope {
    pub principal: Principal,           // set by the shell from the verified credential; never from the request body
    pub request: ServiceRequest,
    pub now: Timestamp,                 // the shell's clock; a field, as a command's `now` (contracts §8)
    pub entropy: [u8; 32],              // fresh random bytes for ids and tokens drawn in this step
}

pub enum Principal {
    Anonymous,                          // no credential
    Account(ActorId),                   // a signed-in account (ADR-1601: `u.` actors)
    Guest { link: LinkId, actor: ActorId },   // a link session (`g.` actor)
    Operator(OperatorId),               // service staff, break-glass only (security-abuse.md §5)
    Service,                            // the service's own timers and rooms
}

pub fn svc_step(state: &ServiceState, env: &ServiceEnvelope)
    -> Result<(ServiceState, Vec<ServiceEffect>), ServiceError>;
```

Each request is decided by a **service table** with the columns of a decision table (`traceability/mechanical-forms.md` §3):
rows are ordered, the first row whose `When` holds decides, the last row is `true`, an `err:` outcome changes nothing and
produces no effect, and `ok(State2, Result, Effects)` gives the new state, the result and the effects in order. `State` is the
`ServiceState`, `Principal`, `Now` and `Entropy` are the envelope's fields, and the payload fields are variables as in
mechanical-forms §3.2.

### type:ServiceState — Everything the service decides from

- **Owner:** SVC

```rust
pub struct ServiceState {
    pub accounts: OrdMap<ActorId, Account>,                 // accounts.md §2
    pub identities: OrdMap<IdentityKey, ActorId>,           // provider identities and passkeys -> account
    pub sessions: OrdMap<TokenHash, SessionRecord>,         // accounts.md §4
    pub replicas: OrdMap<ReplicaId, ReplicaRecord>,         // accounts.md §5
    pub projects: OrdMap<Id<Project>, ProjectRecord>,       // storage.md §2
    pub shares: OrdMap<ShareId, Share>,                     // sharing.md §3
    pub groups: OrdMap<GroupId, Group>,                     // sharing.md §5
    pub friends: OrdSet<(ActorId, ActorId)>,                // sharing.md §5; stored with the smaller id first
    pub friend_requests: OrdMap<(ActorId, ActorId), Timestamp>,
    pub invites: OrdMap<InviteId, Invite>,                  // sharing.md §6
    pub links: OrdMap<LinkId, ShareLink>,                   // sharing.md §6
    pub agent_clients: OrdMap<ClientId, AgentClient>,       // hosted-mcp.md §2
    pub usage: OrdMap<ActorId, Usage>,                      // security-abuse.md §6
}
```

### type:ServiceEffect — What the shell performs after a step

- **Owner:** SVC

```rust
pub enum ServiceEffect {
    Objects(ObjectStoreRequest),                  // storage.md §3: put, get, delete objects of a project namespace
    Refs(RefTableRequest),                        // storage.md §3: compare-and-set of heads
    Audit(AuditRecord),                           // security-abuse.md §4; appended before the step's result is returned
    CloseConnections { account: ActorId, project: Option<Id<Project>>, reason: CloseReason },  // rooms, sync sessions, MCP sessions
    RoomInput { project: Id<Project>, input: RoomControl },   // member grants, revocations, drains (collaboration/index.md §10.1)
    Mail(MailRequest),                            // invites and security notices; the address is in the request only
    Kms(KmsRequest),                              // data keys: create, rotate, destroy (security-abuse.md §5)
    Verify(VerifyJob),                            // sync.md §4: replay of pushed revisions in a sandbox
    Render(RenderJob),                            // thumbnails and server exports with the canonical renderer
}
```

A step's effects are performed in order; `Audit` effects are durable before the result is returned to the caller
(REQ-SVC-014). The shell never decides: every refusal is a row of a table.

## 2. Principals and what each may reach

| Principal | Reaches | Never reaches |
|---|---|---|
| `Anonymous` | sign-in requests, the static pages, a link's view when the link allows anonymous viewing (`sharing.md` §6) | any account data, any project not opened by a link |
| `Account(a)` | its own account; projects and documents where `effective(a, ...)` (`sharing.md` §4) gives a role; its friends and groups | other accounts' e-mail and identities; projects without a role |
| `Guest { link, actor }` | the scope of that link with the link's role (view only unless the link is an edit link, which needs an account) | anything else; no friends, no groups, no sharing |
| `Operator(o)` | the break-glass requests of `security-abuse.md` §5, each audited in the project's log | ordinary requests; project content outside break-glass |
| `Service` | timers (expiry, purge, quota windows) and room inputs | requests on behalf of a person |

## 3. Limits

The numeric limits of the service are declared in the files that own them: accounts and tokens in `accounts.md` §7, storage
and deletion in `storage.md` §6, sync in `sync.md` §7, sharing in `sharing.md` §9, quotas and rates in `security-abuse.md` §7.
Quota values are the defaults of the free plan; a plan changes only those values, never a rule.
