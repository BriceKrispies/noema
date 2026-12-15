# Capabilities, grants and authorization

Owner: SEC. Index: [index.md](index.md). Binding: [contracts.md](../architecture/contracts.md) §2 rules 4, 5 and 8,
§4 (transition), §9 (ownership of `Capability`, `CapabilityGrant`, `Permission`, `permission`).
Decisions: [ADR-1000](../decisions/ADR-1000.md) (capabilities are data checked in transition),
[ADR-1001](../decisions/ADR-1001.md) (capability names), [ADR-1002](../decisions/ADR-1002.md) (trust classes and scopes),
[ADR-1010](../decisions/ADR-1010.md) (CLI credential), [ADR-1011](../decisions/ADR-1011.md) (targets and agent grants),
[ADR-1012](../decisions/ADR-1012.md) (Human base rights, connection actors, bridge profile).

Section numbers are stable: other areas cite §5.2, §8.1 and §9 of this file.

## 1. Model in one page

1. Every request is executed for exactly one `ActorId` (ARCH). The boundary maps each connection to its actor (§3.1) before
   an envelope is built. The core treats the actor as data.
2. Each actor has a trust class (`ActorTrust`). `Host` and `Human` have base rights. `Agent` has only explicit grants.
   Grants (`CapabilityGrant`) are held in `session.permissions` (`PermissionState`, §2).
3. A grant is a capability at a scope. A capability is a namespace right (`read.<ns>`, `write.<ns>`) or a special right
   (`history.rewrite`, `branch.promote`, `branch.merge`, `destructive.confirm`, `export.unaccepted`, `host.clock`, `host.effects`, `host.audit`, `host.user`).
4. Every command needs one or more `Permission` values, one per identifier it names (§4.3). `authorize` (grants.md §4) is
   a pure function of the state and the envelope. It runs inside `transition` as its first step after payload decoding,
   for `Execute` and `DryRun` alike (ADR-1000, rulings-r1 R2.3).
5. Every query needs a `read` permission on its target. A query carries its actor in a `QueryEnvelope { actor, request }`, and
   `query`, inside the core (contracts §4), calls `authorize_query` on that envelope before it reads, as `transition` does for
   commands (grants.md §5, ADR-1018, rulings-r1 R2.2). The host edge may refuse a query early with the same decision and never
   admits one that the core would refuse (MCP tool-generation.md §5, step 8).
6. Least privilege: an actor holds nothing it was not granted, except the base rights of `Host` and `Human` (§3).

## 2. Data structures

Placement (rulings-r1 R1.1, ADR-0130): the types of this section are core types. `Capability`, `CapabilityGrant`, `Permission`,
`PermissionState` and the other plain-data types live in `eidovra-security`; `authorize`, `authorize_query` and
`required_permissions` live in `eidovra-core` (module `authz`). `ConnectionKind` is boundary data and never enters the core.
The Rust blocks state the shape of the code that Noema emits (ADR-0015).

### type:Namespace

- **Owner:** SEC

```rust
/// A command or query namespace, one of the names of contracts §9.1. Syntax: [a-z][a-z0-9]{0,31}; no underscore, as
/// MCP-LINT-001 requires (tool names join namespace and verb with `_`, ADR-0800, rulings-r1 R7.1).
/// Constructor: Namespace::new(&str) -> Result<Namespace, CommandError>; an underscore or any other non-matching text is
/// refused with err:permission.invalid_name.
pub struct Namespace(SmolStr);
```

### type:Capability

- **Owner:** SEC

```rust
/// A right. The canonical text form is given per variant; parsing is exact (no aliases, §8.1).
pub enum Capability {
    Read(Namespace),      // "read.<ns>"         every qry:<ns>.* and subscriptions to events of <ns>
    Write(Namespace),     // "write.<ns>"        every cmd:<ns>.* not listed in §4.2 as special
    HistoryRewrite,       // "history.rewrite"   cmd:history.*, cmd:revision.*, cmd:branch.*, cmd:project.* whose verb is in REWRITE_VERBS
    BranchPromote,        // "branch.promote"    the PER command branch.fast_forward
    BranchMerge,          // "branch.merge"      cmd:branch.merge, on its destination branch (ADR-1017)
    DestructiveConfirm,   // "destructive.confirm" every target of a command whose payload has confirmed = true (ADR-1017)
    ExportUnaccepted,     // "export.unaccepted" cmd:export.* with include_unaccepted = true
    HostClock,            // "host.clock"        cmd:app.tick, cmd:autosave.run, cmd:autosave.probe; Host only
    HostEffects,          // "host.effects"      cmd:effect.result and cmd:job.progress; Host only
    HostAudit,            // "host.audit"        reserved: no command requires it in version 1; Host only (ADR-1017)
    HostUser,             // "host.user"         human-only effects: PickFile, OpenExternal, clipboard read; Host and Human
    UndoOwnBranch,        // "undo.own_branch"   satisfies HistoryRewrite for history.undo, history.redo, history.goto on a branch the caller owns and alone binds (ADR-1610)
}
```

### type:GrantScope

- **Owner:** SEC

```rust
/// Where a grant applies. Containment order: Host ⊇ Project ⊇ Document ⊇ Branch.
/// An Agent grant never has scope Host (rule G9).
pub enum GrantScope {
    Host,
    Project(Id<Project>),
    Document { project: Id<Project>, document: Id<Document> },
    Branch { project: Id<Project>, document: Id<Document>, branch: BranchId },
}
```

### type:CapabilityGrant

- **Owner:** SEC

```rust
/// One granted right. Ord-derived so grants are stored in ordered sets (contracts §2 rule 7).
#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct CapabilityGrant {
    pub capability: Capability,
    pub scope: GrantScope,
}
```

### type:CommandTarget

- **Owner:** SEC

```rust
/// The target of one identifier of a command or query, resolved by §4.3.
/// `None` fields are unresolved; an all-None target is a targetless permission (§4.4).
pub struct CommandTarget {
    pub project: Option<Id<Project>>,
    pub document: Option<Id<Document>>,
    pub branch: Option<BranchId>,
}
```

### type:Permission

- **Owner:** SEC

```rust
/// A required right: the capability needed and the target it is needed on.
/// `path` is the transaction index path (empty at top level) followed by the JSON field path of the identifier.
pub struct Permission {
    pub capability: Capability,
    pub target: CommandTarget,
    pub path: Vec<PathSegment>,
    pub scope_free: bool,         // true for the commands of §4.4 and for cmd:agent.open (§4.2); then `target` is ignored
}
```

`Hash` is derived only for in-memory indexing; ordered collections use `Ord` and iteration order never affects a
result (contracts §2 rule 7).

### type:ActorTrust

- **Owner:** SEC

```rust
pub enum ActorTrust {
    Host,    // the host process; actor id "host"
    Human,   // the native user interface and a verified CLI run; actor ids "user" and "cli"
    Agent,   // an MCP agent session, the paired browser bridge; every other actor id
}
```

### type:ConnectionKind

- **Owner:** SEC

```rust
/// The kind of connection that produced an envelope or a query. The boundary sets it; the core never reads it.
pub enum ConnectionKind {
    HostInternal,                  // the host process
    NativeUi,                      // the native interface in the host process
    CliVerified,                   // a CLI run presenting the CLI credential (ADR-1010)
    CliUnverified,                 // a CLI run without a valid credential
    Bootstrap,                     // HTTP with the discovery bearer token and no agent session
    AgentSession,                  // HTTP with a valid agent token
    Bridge,                        // the paired browser bridge (host-hardening.md §4)
    Embedder,                      // the embedding host's control connection to a child process after pairing (platforms/embedding.md §7, §9; ADR-1169)
}
```

### type:GrantSource

- **Owner:** SEC

```rust
pub enum GrantSource {
    Profile { profile: ProfileName, granted_by: ActorId },   // from apply_profile, agent.open or the bridge pairing
    Manual { granted_by: ActorId },                          // from permission.grant
}
```

### type:ActorPermissions

- **Owner:** SEC

```rust
pub struct ActorPermissions {
    pub trust: ActorTrust,
    pub grants: OrdMap<CapabilityGrant, GrantSource>,        // at most GRANTS_PER_ACTOR_MAX = 1024 entries
}
```

### type:ProfileName

- **Owner:** SEC

```rust
/// Profile name: a key of GrantPolicy. Syntax [a-z][a-z0-9_-]{0,31}.
pub struct ProfileName(SmolStr);
```

### type:GrantPolicy

- **Owner:** SEC

```rust
pub struct GrantPolicy {
    pub profiles: OrdMap<ProfileName, OrdSet<Capability>>,   // at most PROFILES_MAX = 16 entries
}
```

### type:PermissionState

- **Owner:** SEC

```rust
pub struct PermissionState {
    pub actors: OrdMap<ActorId, ActorPermissions>,           // at most ACTORS_MAX = 256 entries
    pub policy: GrantPolicy,
    pub revision: u64,                                        // +1 when a permission.* command has changed = true (grants.md §3)
}
```

`PermissionState` is a field of `SessionState` (ARCH, requested in [_interfaces.md](_interfaces.md)). It is not persisted
in the project store, not part of revisions, and not undoable (grants.md §3). The boundary restores `policy` from the host
preference file at start; `policy` never contains a grant for a concrete actor.

At start no actor has an entry and no revision has been counted (`architecture/state-model.md` section 7). The boundary restores `policy` from the host preference file after start (`grants.md` section 3, "The policy is restored from the preference file at start"), so the pure initial value holds the empty policy, which grants nothing. Section 9 ships a default `GrantPolicy`; the owner decided on 2026-12-11 that the first state holds the empty policy and the boundary installs the policy (ledger WG-6730, decision 1).

```noema permission_state.initial
def permission_state.initial :: permission_state.
permission_state.initial := PermissionState(map.empty(), GrantPolicy(map.empty()), 0).
```


## 3. Actors, connections and base rights

### 3.1 Connection kinds and the actor each one maps to

| Connection (`ConnectionKind`) | `ActorId` | Trust | Base rights | Explicit grants |
|---|---|---|---|---|
| `HostInternal` | `host` | `Host` | every capability at scope `Host` | not used |
| `NativeUi` | `user` | `Human` | §3.2 | none |
| `CliVerified` | `cli` | `Human` | §3.2 without every `host.*` capability (ADR-1017) | none |
| `CliUnverified` | `cli-unauthenticated` | none | none | none: every command and query is refused |
| `Bootstrap` | `bootstrap` | none | none | none; the only permitted command is `cmd:agent.open`, under rule G8b. A stdio connection holds this authority until its own `agent.open` succeeds (the stdio rule below) |
| `AgentSession` | the session's actor (MCP, `agent-sessions.md` §2.1) | `Agent` | none | the session's grants. Over Streamable HTTP the connection's actor is the actor of the request's `Agent` token (host-hardening.md T7, T8). Over stdio it is the session bound by the connection's own `agent.open` (the stdio rule below) |
| `Bridge` | `bridge` | `Agent` | none | profile `bridge` at `Project(p)` (§9) |
| `Embedder` | `host` | `Host` | §3.2 (every capability at scope `Host`) | not used. The control connection of an embedding host to the child process it started, authenticated by the pairing token of `platforms/embedding.md` §7.2 (owner-approved 2026-12-12, ledger WG-6766 Q10) |

Rules:

- The boundary produces exactly one `ActorId` for each connection, before the envelope is built (contracts §4, runtime).
  Reserved names are `host`, `user`, `cli`, `sdk`, `cli-unauthenticated`, `bootstrap` and `bridge`. An agent session can never
  receive a reserved name (`err:permission.invalid_name`, REQ-SEC-037).
- **Token state.** The six token states of a request are valid, expired, consumed, unknown, closed session and two headers (host-hardening.md T3, T4, T6, T7, T8). Only a valid token yields the actor and trust of the table above. For every connection kind that carries a token (`CliVerified`, `Bootstrap` over HTTP, `AgentSession`, `Bridge`, `Embedder`), any other token state yields no actor and no trust, and the request is refused with status 401 and `err:permission.token_invalid` (host-hardening.md T7). The kinds that carry no token (`HostInternal`, `NativeUi`, `CliUnverified`) ignore the token state: they always yield the actor and trust of their row. This is the table of 48 results (8 kinds times 6 token states) that AC-SEC-037.1 checks.
- **The embedding engine** (platforms/embedding.md, ADR-1169) is **Host trust for its session**. An engine that links the embedding library runs its commands and queries through the C ABI as the `host` actor on a `HostInternal` connection, because the library is in the host's process; the interface's own input events run as `user` on a `NativeUi` connection, as in the native application. An engine that drives a separate Eidovra window (mode 1) is the `Embedder` connection above, which also resolves to actor `host`, trust `Host`, after the pairing token of embedding §7.2 was accepted, and before it holds no authority. MCP agents are not embedders: they stay `AgentSession` or `Bridge` connections with `Agent` trust and explicit grants only, they cannot call `cmd:embed.*` (no profile of §9 holds `write.embed` or `read.embed`), and they never see the pairing token.
- A stdio connection carries no token (host-hardening.md T10). Before its own `agent.open` succeeds it is the `Bootstrap` connection and holds only the bootstrap actor's authority of §3.1 and rule G8b. A successful `agent.open` on it binds the connection to the session that was opened; from then the connection's actor is the session's actor, with the session's grants and the `AgentSession` trust. The binding is host connection state outside `AppState`; it is never persisted and never shared. A bound connection cannot issue `agent.open` again (ADR-1019 rule 1). When the session closes or the connection ends, the binding is removed and the connection holds no authority, and it is never returned to the bootstrap actor.
- An actor with a `permission` entry uses the entry's trust. An actor without an entry uses the trust of its reserved
  name (`host` to `Host`; `user`, `cli` and `sdk` to `Human`) and holds no grants. Any other actor without an entry holds
  nothing (grants.md §4).

### 3.2 Base rights

| Trust class | Base rights | Explicit grants |
|---|---|---|
| `Host` | every `Capability` at scope `Host` | not applicable |
| `Human` | every `Capability` at scope `Host` except `host.clock`, `host.effects`, `host.audit`; for actor `user`, `host.user` is included, and for actors `cli` and `sdk`, every `host.*` capability is excluded (rulings-r1 R7.4, ADR-1017) | not used: a human actor is never granted explicitly |
| `Agent` | none | required for every right |

Rules:

- The `Host` and `Human` base sets are computed by the code, not stored: `base_rights(trust)`. They are not
  enumerated in `grants`, so adding a namespace to contracts §9.1 cannot silently widen a stored grant set.
- `host.clock`, `host.effects` and `host.audit` are in the base set of `Host` only. No `host.*`
  capability is ever granted: `permission.grant` refuses its text with `err:permission.invalid_capability` and a profile that contains one is invalid (rule G4).
- `host.user` is held by the `Human` actor `user` as a base right, so the native interface can pick files, open external
  targets and read the clipboard. It is never held by `cli`, `sdk`, `Agent` or `Bridge` (ADR-1017).
- `CliVerified` is the CLI run. Neither the CLI crate nor `eidovra-sdk` holds a capability of its own.
- The in-process SDK client (`eidovra-sdk` with no host, automation/sdk.md §2) has no connection and no `ConnectionKind`
  value, and presents no credential. The process that links it runs it as actor `sdk` with the Human base rights of this
  section minus every `host.*` capability. A remote SDK client is not a Human-trust connection: it is bound to one agent
  session and holds that session's grants (ADR-0817 decision 1; agent-sessions.md §4). This removes the `SdkRun` connection
  kind, which ADR-0816 point 4 and ADR-1017 item 4 named, for remote transports (DEF-SEC-R4-602, ADR-0817 decision 3).
- The `eidovra-bench` tool crate (PERF; rulings-r1 R7.4, CI-PERF-04) is not a connection. It submits no envelope, holds no
  capability, and its clock read is outside `transition`, `authorize` and every capability check. `host.clock` stays
  `Host`-only, and the actors `cli` and `sdk` hold no `host.*` capability.

## 4. Required permissions of a command or query

### 4.1 Rule

`required_permissions(&Command, &SessionState, &ProjectState) -> Result<Vec<Permission>, PermissionError>` is a pure
function. It is total over `Command` (contracts §4). It returns one `Permission` per identifier and per required
capability, in the order of §4.2. An unknown namespace or verb is never returned as an empty list: the default rule
applies, so a new command is protected by its namespace without any table edit. It reads `SessionState` (the active document
and the branches of open documents, §4.3) and `ProjectState` (only through `owner_of` and `project_of`), and nothing else. The
call of grants.md §4 step 3 passes `&env.command, &state.session, &state.project`.

### type:PermissionError

- **Owner:** SEC

```rust
/// The failure type of required_permissions. It is returned only for a required scope field that is absent from a payload
/// the decoder accepted. Maps to err:permission.invalid_scope with details missing = the field name. For an Agent caller
/// authorize returns err:permission.denied instead (grants.md §4 step 3).
pub enum PermissionError {
    MissingScope { missing: SmolStr },   // "project", "document" or "branch"
}
```

### 4.2 Table

| Command pattern | Required capability | Target | Notes |
|---|---|---|---|
| `cmd:<ns>.<verb>` (default) | `Write(<ns>)` | §4.3 | Any command not matched by a row below |
| `cmd:history.*`, `cmd:revision.*`, `cmd:branch.*`, `cmd:project.*` with `<verb>` in REWRITE_VERBS | `Write(<ns>)` and `HistoryRewrite` | §4.3 | Both are required |
| `cmd:document.revert` (PER, persistence/commands-document-activate-revert.md) | `Write(document)` and `HistoryRewrite` | §4.3 | A named row, because the `document` namespace is not in the REWRITE rule above. It resets the head of a branch and empties its undo stack, which is a history rewrite. The `DestructiveConfirm` row below also applies through `confirmed`. Under §9 the `author` profile excludes `HistoryRewrite`, so no default profile lets an agent revert; only the opt-in `trusted` profile of ADR-1168 does, and a Host or Human actor needs no grant |
| `cmd:history.undo`, `cmd:history.redo`, `cmd:history.goto` on a branch whose `BranchDef.owner` is the caller and that no other actor binds | `Write(history)` and either `HistoryRewrite` or `UndoOwnBranch` | §4.3 | ADR-1610 item 3. Checked before the REWRITE row above, which applies to every other branch. `UndoOwnBranch` never satisfies `HistoryRewrite` for any other verb or branch |
| `cmd:live.undo`, `cmd:live.redo` (COL) | `Write(live)` | §4.3 | The verb rule of REWRITE_VERBS does not apply to `live` (ADR-1610 item 2); the decision tables allow only the caller's own revisions (`collaboration/live-undo.md` §2) |
| `branch.fast_forward` (PER) | `Write(branch)` and `BranchPromote` | the destination branch argument | Promotion |
| `cmd:export.*` | `Write(export)` | §4.3 | Files written under the export root (filesystem-scope.md) |
| `cmd:export.*` with payload `include_unaccepted = true` | `Write(export)` and `ExportUnaccepted` | §4.3 | |
| `cmd:app.tick` | `HostClock` | scope-free (§4.4) | |
| `cmd:effect.result` | `HostEffects` | scope-free (§4.4) | |
| `cmd:autosave.run`, `cmd:autosave.probe` | `HostClock` | scope-free (§4.4) | Host only, as `cmd:app.tick`: the timer-driven autosave and the recovery probe are issued by the host (PER autosave-recovery.md). These two rows take precedence over the default `Write(<ns>)` row, so it never applies to them. An actor of `Human` trust (`user`, `cli`, `sdk`; `has_right` refuses `HostClock`) and an `Agent` or `Bridge` actor (no `host.clock` grant can be issued to an agent, G9 and ADR-1017) are refused with `err:permission.denied` and no store request is made |
| `cmd:agent.open` | `Write(agent)` at any scope (scope-free) | the child's `ScopeArg`, a required field | An `Agent` is refused with `err:permission.denied` whatever it holds (rule G2(d), grants.md §4 step 2), so the child's grants are those of a profile of the validated policy (rule G8) and the shape rule G9 applies (grants.md §2 and §4 step 2a; ADR-1018). At the MCP layer only the bootstrap actor may call it (ADR-0814, ADR-1019) |
| `cmd:agent.close` | `Write(agent)` | the closed session's recorded scope | The `host` actor holds it by base rights (closes with `IdleTimeout` and `HostShutdown`); an `AgentRequest` close uses the session's own `Write(agent)` grant (rule G8b, grants.md §2, covers `agent.open` only) |
| `cmd:permission.grant`, `cmd:permission.apply_profile` | `Write(permission)` | the payload `ScopeArg` | Agents are always refused (rule G2) |
| `cmd:permission.revoke` | `Write(permission)` | the payload `ScopeArg` | Agents need covering scope (rule G2) |
| `cmd:permission.revoke_all` | `Write(permission)` | scope-free (§4.4); its `actor` field is not an identifier of §4.3 | `Host` or `Human` only (G2(c)): an `Agent` is refused by grants.md §4 step 2 |
| `cmd:job.progress` | `HostEffects` | scope-free (§4.4) | Host only (G11). The job adapter is a host component (effects-jobs.md, rule R4) |
| `cmd:job.cancel` | `Write(job)` | scope-free (§4.4) | `Host` or `Human`; an `Agent` or `bridge` is refused by G11 whatever it holds. Removed from the `author` and `bridge` profiles (§9) |
| `cmd:branch.merge` | `Write(branch)` and `BranchMerge` | the destination branch argument | A merge writes the destination branch. `Write(branch)` is the namespace right (PER diff-merge.md §9) and `BranchMerge` the special right; both are checked on the destination, whose resolution (§4.3) must lie inside the grant's scope (ADR-1017) |
| any command whose payload has `confirmed = true` (PER §1, rule 3) | `DestructiveConfirm`, in addition to the command's own rows | the same targets as the command | `Host` and `Human` actors may set `confirmed`. An `Agent` may set it only when it holds `DestructiveConfirm` from the `trusted` profile (grants.md G10, ADR-1168); any other `Agent` is refused. The registry lists the commands carrying the field (ADR-1017) |
| `cmd:permission.set_policy` | `Write(permission)` | scope-free (§4.4) | Agents are always refused |
| `cmd:embed.attach`, `cmd:embed.detach` | `Write(embed)` | scope-free (§4.4) | Host only in practice: `Host` and `Human` hold it as a base right, an `Agent` is refused by G13 whatever it holds, and the tables also require `host.user` (platforms/embedding.md §11.3). Every `qry:embed.*` needs `Read(embed)`, which no default profile holds |
| `cmd:txn.apply` | union of the children's requirements | per child | §4.5 |

REWRITE_VERBS = { `undo`, `redo`, `jump`, `reset`, `delete`, `discard`, `revert`, `squash`, `prune`, `gc`, `rebase`, `drop`,
`rewrite` }. A verb is matched on its last segment after the namespace. A future owner command whose verb is in this set
gets `HistoryRewrite` automatically; a new verb with the same effect must be added here by an ADR. The namespace `document`
is outside this rule: its one command with a REWRITE verb, `cmd:document.revert`, has its own row above, and any future
`document` command that rewrites history needs a row of its own in the same way.

### 4.3 Target resolution

Target resolution is type-directed and has no hand-maintained list.

1. **Identifier fields.** Every payload field whose Rust type is `Id<T>`, `Option<Id<T>>`, a collection of `Id<T>`, or a
   struct that contains one is a *target field*. The command registry generates the list of target fields of each
   command; a registry test asserts that the list equals the set of identifier-typed fields (TEST-SEC-042). Each target
   field is one `Permission` with `path` set to its JSON field path.
2. **Owner lookup.** The two functions of rulings-r1 R13.3, both pure, take the project state and any identifier:
   `owner_of(&ProjectState, AnyId) -> Option<OwnerRef>` gives the owner of an entity, and
   `project_of(&ProjectState, AnyId) -> Option<Id<Project>>` gives the project that holds it. Their definitions are PER's
   (`persistence/target-resolution.md`, REQ-PER-130 and its owner index; the library-entry form is DEF-PER-R9-600). The
   owning document is the `OwnerRef` of a document-held entity. For an identifier `id` of type `T`:
   - `T = Document`: the document is `id`, and the project is `project_of(&ProjectState, id)`.
   - `T = Project`: the project is `id`; the document and branch are `None`.
   - a library entry (`LibraryPalette`, `Generator`, `Material`, `ColorRamp`, `Pattern`, and `Brush` of `Libraries`, and a
     project-level `ExportProfile`; `persistence/library-scope.md` section 1, rule 1): `owner_of` names no owning document
     (the entry has project scope), and the project is `project_of(&ProjectState, id)`, the project whose
     `Libraries` hold the entry. The document and branch are `None`, and the target is project scope. The result is
     `Some(project)` for an entry that a project holds, so an agent that holds the library command's grant at project scope
     passes the covering check and its command is accepted as a project edit (`persistence/library-scope.md`
     rule 2, ADR-1560). An agent without that grant is refused with `err:permission.denied` at step 4, as for any target it may not
     reach. An identifier that no project holds resolves to `None` and is refused in the same way, so the response reveals
     nothing about the entry. PER's own statement of this refusal order is DEF-PER-R9-601.
   - any other `T`: `owner_of(&ProjectState, id)` gives the owning document `d`, and the project is
     `project_of(&ProjectState, id)`, which is the project that holds `d`. `owner_of` gives `None` for a `Revision`
     and a `Checkpoint`, so those are unresolved for an agent (step 4). For an agent session identifier the target is the
     session's recorded `ScopeArg`, read from `SessionState`, not from `owner_of`.
   - `T = Branch` (`BranchId`, persistence/revisions-branches.md): the target is that branch. Its document is
     `owner_of(&ProjectState, id)` (PER gives the owning document of a branch) and its project is
     `project_of(&ProjectState, id)`. The identifier is never replaced by the session branch, so a payload that names
     branch `main` of `d` is resolved to `main` of `d` (DEF-SEC-R11-501).
   - For any other `T` that names no branch, the branch is `session.documents[doc].branch` when the document is open
     (ARCH `OpenDocument`), else `None`.
3. **Active document.** A command in a document namespace (§4.4 excludes the others) with no target field acts on
   `session.active_document`, with the branch of that document. With no active document the target is all-`None`.
4. **Unresolved targets.** An identifier that `owner_of` does not find, or a document that is not open, gives a target
   with `None` fields. For an `Agent` such a permission is refused with `err:permission.denied`, so the response does
   not reveal whether the identifier exists. For `Host` and `Human` the base rights apply and the owner returns its own
   error (`*.not_found`, `document.not_open`).
5. **Cross-document references.** A command that names an identifier of document `e` from a payload of document `d` gets
   one permission per identifier. Both must be covered. Reading a referenced entity counts (fail closed).

### 4.4 Targetless commands (scope-free rule)

A command in one of the namespaces `app`, `effect`, `job` or `diag`, and the commands `autosave.run`, `autosave.probe`,
`permission.set_policy` and `permission.revoke_all` (their rows of §4.2 are scope-free), have no document target. It is
covered by any grant of its capability at any scope (**scope-free rule**, ADR-1002, narrowed by ADR-1011). Host-only
commands (`app.tick`, `effect.result`, `job.progress`, `autosave.run`, `autosave.probe`) are refused for every other trust class by their
capabilities, so the scope-free rule grants them nothing outside `Host`. `cmd:permission.set_policy` and
`cmd:permission.revoke_all` are targetless as well, and their only holders are `Host` and `Human`: an `Agent` is refused
by grants.md §4 step 2 before any target is resolved. Rule 3 of §4.3 does not apply to them, because they are scope-free.

### 4.5 Transactions

`cmd:txn.apply { commands }` requires the union of its children's permissions, each with `path = [index] ++ field path`.
Each child is authorized as its own envelope (grants.md §4 step 2b): the steps 1, 2, 2a, 3 to 5 and the G10 check of
grants.md §4 run for that child with the envelope's actor, so a `permission.grant`, an `agent.open` and a child with `confirmed = true` are each refused with the code its top-level form
returns. The transaction is refused before any child runs when any child is refused. The error is the first refused child
(lowest index) with its path, so the ARCH atomicity rule and the authorization error agree (DEF-SEC-R11-500).

### 4.6 Queries

| Query pattern | Required capability | Target |
|---|---|---|
| `qry:<ns>.<noun>` | `Read(<ns>)` | the identifier fields of the request (§4.3, same resolution); else its `document` argument |
| `qry:agent.*` | `Read(agent)` | as above (the session's recorded scope) |
| `qry:permission.*` | `Read(permission)` | the `ScopeArg` or actor argument as §4.3; `qry:permission.actor` for the caller's own actor needs no grant (permission-commands.md §3) |

Rules:

- A query with no target field and no `document` argument is **targetless**. For an `Agent` it is refused with
  `err:permission.invalid_scope` (`missing = "document"`). No scope-free rule applies to queries, so a Document-scoped
  reader cannot read every document with one query.
- Event subscriptions require `Read(ns)` on the namespace of each event kind and on the target of the subscription.
- A query naming an unresolved identifier is refused for an `Agent` with `err:permission.denied` (§4.3 rule 4).

### 4.7 Effect egress

Effects that need `host.user` (`PickFile`, `OpenExternal`, a clipboard read) are not rows of §4.2. They are checked by
`authorize_effects` (grants.md §4.1), which `transition` runs after the handler returns its effects and before commit.
A refusal returns `err:permission.denied` as the command's result, changes no state and executes no effect.

## 5. Covering

### 5.1 Covering of a target

```rust
/// True when `scope` contains `target`. Pure.
pub fn covers(scope: &GrantScope, target: &CommandTarget) -> bool {
    match scope {
        GrantScope::Host => true,
        GrantScope::Project(p) => target.project == Some(*p),
        GrantScope::Document { project, document } =>
            target.project == Some(*project) && target.document == Some(*document),
        GrantScope::Branch { project, document, branch } =>
            target.project == Some(*project) && target.document == Some(*document)
            && target.branch == Some(*branch),
    }
}
```

A target with an unresolved field is covered by no scope except `Host`, and `Host` scope is not held by agents (G9).

`covers` as a definition (the match above; a target field that is `None()` is equal to no `Some(..)`):

```noema covers
def covers :: grant_scope -> command_target -> bool.
covers(Scope, Target) :=
    case(Scope, [ Host() => true
                , Project(P) => project(Target) == Some(P)
                , Document(P, D) => project(Target) == Some(P) and document(Target) == Some(D)
                , Branch(P, D, B) => project(Target) == Some(P) and document(Target) == Some(D) and branch(Target) == Some(B) ]).
```

### 5.2 Scope containment between scopes

```rust
/// True when every target named by `inner` is named by `outer`. Pure. Used by rules G8 and G2.
pub fn scope_covers(outer: &GrantScope, inner: &GrantScope) -> bool {
    match (outer, inner) {
        (GrantScope::Host, _) => true,
        (_, GrantScope::Host) => false,
        (GrantScope::Project(p), GrantScope::Project(q)) => p == q,
        (GrantScope::Project(p), GrantScope::Document { project, .. })
        | (GrantScope::Project(p), GrantScope::Branch { project, .. }) => p == project,
        (GrantScope::Document { project: p, document: d }, GrantScope::Document { project: q, document: e }) => p == q && d == e,
        (GrantScope::Document { project: p, document: d }, GrantScope::Branch { project: q, document: e, .. }) => p == q && d == e,
        (GrantScope::Branch { project: p, document: d, branch: b }, GrantScope::Branch { project: q, document: e, branch: c }) => p == q && d == e && b == c,
        _ => false,
    }
}
```

Rule G9 applies to `cmd:agent.open` (grants.md §2 and §4 step 2a). An `Agent` never opens a session (G2(d)), so no child scope is derived from an agent's grant; the openers (bootstrap, `Host`, `Human`) take the scope from the required `ScopeArg`, and a Host-scoped child is `err:permission.invalid_scope` (G9).

## 6. Grant and revoke rules

Rules G1 to G9 are defined in [grants.md](grants.md) §2. They are part of this file's model (§5.2 and §8.1 are cited by
other areas). Summary: G1 no-op grants; G2 who may grant and revoke; G3 no escalation and no runtime grant path; G4 `host.*` never granted; G5
exact revoke; G6 profiles; G7 only `permission.*` and `agent.close` change agent grants; G8 `agent.open` installs a validated profile and is refused for an `Agent`; G8b the bootstrap exception; G9 no agent grant at `Host` scope. The grants of
an opened session are installed by the `agent.open` transition itself (rulings-r1 R7.2).

## 7. Query authorization

`query` takes a `QueryEnvelope { actor, request }` and calls `authorize_query` on it before it reads (grants.md §5, ADR-1018).
`authorize`, `authorize_query` and `required_permissions` are in the `authz` module of `eidovra-core` (ADR-0130); the data
types of this file are in `eidovra-security` (rulings-r1 R1.1). A refusal returns the `err:permission.*` code of §4.6 as a
`QueryError`, with no details for an agent caller. The host edge holds the connection's actor and builds the envelope; it
may refuse early, but only with the decision `authorize_query` gives for that envelope. Both commands and queries are checked
by pure functions; no capability is checked by I/O code.

## 8. Names, errors and lookups

### 8.1 Canonical names

`Capability::text()` and `Capability::parse(&str)` are inverse and exact:

| Text | Variant |
|---|---|
| `read.<ns>` | `Read(ns)` |
| `write.<ns>` | `Write(ns)` |
| `history.rewrite` | `HistoryRewrite` |
| `branch.promote` | `BranchPromote` |
| `branch.merge` | `BranchMerge` |
| `destructive.confirm` | `DestructiveConfirm` |
| `export.unaccepted` | `ExportUnaccepted` |
| `host.clock`, `host.effects`, `host.audit`, `host.user` | `HostClock`, `HostEffects`, `HostAudit`, `HostUser` |

Text is lowercase ASCII, at most 40 bytes. `Capability::parse` refuses any other text with
`err:permission.invalid_capability`. There are no aliases: `diag.read` is not accepted, `read.diag` is.

### 8.3 Generators of actor, capability and scope arguments

The property criteria that say "random permission commands" (AC-SEC-008.1, AC-SEC-009.1) draw their payloads from these generators; the one per command is in `permission-commands.md` section 2. `gen.ActorId` draws the text of an actor id: an agent id of the form `agent-<decimal>`, a reserved name of section 3.1, or a text that breaks the actor syntax. `gen.CapabilityText` draws the text of a capability: each canonical form of section 8.1 over a drawn namespace, the four `host.*` texts, and texts that `Capability::parse` refuses. `gen.ScopeArg` draws a scope argument of each of the four kinds, from the (project, document, branch) triples `Known` that exist in the state the test built or from an absent triple. A test depends only on the criterion, not on a particular drawn value.

```noema gen.ActorId
def gen.ActorId :: u64 -> u64 -> actor_text.
gen.ActorId(Seed, Case) :=
    rand.pick(seed.derive(Seed, "kind"), Case,
        [ str.concat("agent-", str.of_u64(rand.u64(seed.derive(Seed, "agent"), Case)))
        , rand.pick(seed.derive(Seed, "reserved"), Case, ["host", "user", "cli", "sdk", "cli-unauthenticated", "bootstrap", "bridge"])
        , str.concat("Bad ", str.of_u64(rand.u64(seed.derive(Seed, "bad"), Case))) ]).
```

```noema gen.CapabilityText
def gen.CapabilityText :: u64 -> u64 -> capability_text.
gen.CapabilityText(Seed, Case) :=
    Namespace is rand.pick(seed.derive(Seed, "namespace"), Case, ["sprite", "document", "layer", "permission", "agent", "project", "export", "app", "diag", "job"]),
    rand.pick(seed.derive(Seed, "form"), Case,
        [ str.concat("read.", Namespace), str.concat("write.", Namespace)
        , "history.rewrite", "branch.promote", "branch.merge", "destructive.confirm", "export.unaccepted"
        , "host.clock", "host.effects", "host.audit", "host.user"
        , "diag.read", str.concat("write_", Namespace), "" ]).
```

```noema gen.ScopeArg
def gen.ScopeArg :: u64 -> u64 -> array(scope_triple) -> scope_arg.
gen.ScopeArg(Seed, Case, Known) :=
    Triple is rand.pick(seed.derive(Seed, "triple"), Case,
        array.append(Known, [ScopeTriple(Id(rand.range(seed.derive(Seed, "project_hi"), Case, 0, 9223372036854775807), rand.u64(seed.derive(Seed, "project_lo"), Case)),
                                         Id(rand.range(seed.derive(Seed, "document_hi"), Case, 0, 9223372036854775807), rand.u64(seed.derive(Seed, "document_lo"), Case)),
                                         "absent")])),
    rand.pick(seed.derive(Seed, "kind"), Case,
        [ Host()
        , Project(project(Triple))
        , Document(project(Triple), document(Triple))
        , Branch(project(Triple), document(Triple), branch(Triple)) ]).
```

### 8.2 Errors

The error codes are defined in [permission-commands.md](permission-commands.md) §5. This file uses `err:permission.denied`,
`err:permission.invalid_scope`,
`err:permission.invalid_capability`, `err:permission.actor_is_base`, `err:permission.actor_not_permitted` and
`err:permission.invalid_name`.

## 9. Profiles

The default `GrantPolicy` shipped with the product. The boundary may replace it only through `permission.set_policy`
(human actors) or the preference file, which the boundary validates with the same rules (`err:permission.policy_invalid`).
The universe is `U` = `Read(ns)` and `Write(ns)` for every namespace `ns` of contracts §9.1 (`U_ns`) plus the special
capabilities of §2.

| Profile | Capabilities | Excluded on purpose |
|---|---|---|
| `author` | `Read(ns)` for `ns` in `U_ns` \ {`permission`, `embed`, `live`}; `Write(ns)` for `ns` in `U_ns` \ {`project`, `export`, `permission`, `app`, `diag`, `job`, `embed`, `live`} | `Read(live)` and `Write(live)` (live editing is for members, never agents, ADR-1610 item 5), `Write(project)`, `Write(export)`, `Write(permission)`, `Write(app)`, `Write(diag)`, `Write(job)` (job control is not an agent command, G11), `Read(permission)`, `Read(embed)` and `Write(embed)` (the embedding namespace is for the embedding host, G13), `HistoryRewrite`, `BranchPromote`, `BranchMerge`, `DestructiveConfirm`, `ExportUnaccepted`, every `host.*` |
| `reviewer` | `Read(ns)` for `ns` in `U_ns` \ {`permission`} | every `Write`, `HistoryRewrite`, `BranchPromote`, `BranchMerge`, `DestructiveConfirm`, `ExportUnaccepted`, `Read(permission)` |
| `exporter` | `author` plus `Write(export)` | `ExportUnaccepted` (needs a manual human grant) |
| `bridge` | `author` plus `Write(export)`, minus `Write(agent)` | `Write(agent)`, every exclusion of `author` except `Write(export)` |
| `editor` | `author` plus `Read(live)`, `Write(live)` and `UndoOwnBranch` (ADR-1610) | every exclusion of `author` except `Read(live)` and `Write(live)`; `HistoryRewrite`, `BranchPromote`, `BranchMerge`, `DestructiveConfirm`; `Write(export)` and `Write(project)` come only from the download rights of ADR-1605, never from the profile. Applied only by the service as `Host` to a hosted member (`service/sharing.md` §4); never offered to an agent session |
| `trusted` | `author` plus `DestructiveConfirm` and `HistoryRewrite` (ADR-1168) | `BranchPromote`, `BranchMerge`, `ExportUnaccepted`, `Read(permission)`, `Write(permission)`, every `host.*` |

Rules:

- `trusted` (ADR-1168) is an opt-in profile. It is never a default: no session holds it unless a `Host` or `Human` actor
  names it, through `permission.apply_profile` or through the profile choice of `agent.open` (agent-sessions.md §2.3 and §8).
  An `Agent` that applies it to itself is refused with `err:permission.denied` (grants.md G2). With its two extra rights an
  agent may set `confirmed = true` (grants.md G10) and call a history rewrite such as `document.revert`. The refusals of
  grants.md G2, G8b, G9 and G11
  (`permission.grant`, `permission.apply_profile`, `permission.revoke_all`, `permission.set_policy`, `host.clock`, the clipboard,
  `agent.open` and `job.cancel`) hold for a session of `trusted` as for any other profile. A session of `trusted` is audited
  for each destructive or history-rewriting call it makes (audit-and-secrets.md §2.4, rule C8). A `Host` or `Human` actor
  revokes either extra right with `permission.revoke` (grants.md G5) at any time.

- `author` includes `Write(agent)`, so an agent may close its own session (`agent_close`). Opening a child session is
  restricted at the MCP layer to the bootstrap actor (ADR-0814, ADR-1019). The core refuses an `Agent` opener (rule G2(d)), so
  no open reaches the handler from an agent.
- UI grants (contracts §9.1 namespaces `ui`, `workspace`, `panel`, `viewport`, `selection`, `prefs`). The read grants are
  `Read(ui)`, `Read(workspace)`, `Read(panel)`, `Read(viewport)`, `Read(selection)` and `Read(prefs)`. The write grants are
  `Write(ui)`, `Write(workspace)`, `Write(panel)`, `Write(viewport)`, `Write(selection)` and `Write(prefs)`. The `Host` and `Human`
  actors hold all of them as base rights. `author` holds all twelve, `reviewer` holds the six reads only, `exporter` holds what
  `author` holds, and `bridge` holds what `author` holds minus `Write(agent)`. These are the grants that
  frontend/application-shell/commands-queries.md §5 cites for the shell's queries and commands.
- `Read(permission)` is excluded from every default profile. Only `Host` and `Human` read other actors' grants; an agent
  reads its own actor through `qry:permission.actor` (permission-commands.md §3). A policy profile containing `Read(permission)`,
  `Write(permission)` or any `host.*` capability is invalid.
- Profiles are data in `GrantPolicy`. Changing a profile changes only future `apply_profile` and `agent.open` calls and
  the bridge profile of future pairings; existing grants are not rewritten.

## 10. Invariants

The invariants that govern this file (INV-SEC-001 to INV-SEC-003) are defined in [index.md](index.md) §12.

## 11. Requirements

The requirements of this model (REQ-SEC-001 to REQ-SEC-007, and REQ-SEC-038 in [permission-commands.md](permission-commands.md) §6) are
defined in [capability-requirements.md](capability-requirements.md) so that this file stays within the size of the area's other files.
