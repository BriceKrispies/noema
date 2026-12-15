# permission.* commands, queries and error codes

Owner: SEC (namespace `permission`, contracts §9.1). Index: [index.md](index.md). Model: [capabilities.md](capabilities.md),
grant rules: [grants.md](grants.md).
Concepts used: `ActorId`, `CommandEnvelope` and `CommandError` (ARCH), `Id<Document>`, `BranchId`, `Id<Project>` (DATA, PER).

Every command in this file is a session command: it changes `session.permissions` only. It is not undoable,
writes no revision, and a rejected call changes nothing (INV-SEC-001). A successful call is committed only after its
audit record is durable (audit-and-secrets.md §2.4, rule C1 and ADR-1015).

Command arguments name capabilities by their canonical text (capabilities.md §8.1). The text is parsed by
`Capability::parse`, so an unknown text is refused before any state is read.

## 1. Scope argument

### type:ScopeArg

- **Owner:** SEC

```rust
/// JSON: {"kind":"host"} | {"kind":"project","project":"prj_..."} |
///       {"kind":"document","project":"prj_...","document":"doc_..."} |
///       {"kind":"branch","project":"prj_...","document":"doc_...","branch":"<name>"}
/// Parsed into GrantScope. The referenced project, document and branch must exist (PER) or
/// err:permission.invalid_scope is returned. A kind of "host" is refused with `err:permission.invalid_scope` for an actor that holds `Write(agent)` (rule G9, grants.md §4 step 2a).
pub enum ScopeArg {
    Host,
    Project { project: Id<Project> },
    Document { project: Id<Project>, document: Id<Document> },
    Branch { project: Id<Project>, document: Id<Document>, branch: BranchId },
}
```

### type:ScopeRecord

- **Owner:** SEC

```rust
/// The identifiers of a scope as recorded in the audit log (audit-and-secrets.md §2.1). Identifiers are not secret.
pub struct ScopeRecord {
    pub kind: String,                 // "host", "project", "document", "branch"
    pub project: Option<String>,      // prj_... text
    pub document: Option<String>,     // doc_... text
    pub branch: Option<String>,       // branch name
}
```

## 2. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.sec_grants_per_actor_max` | `1024` | grants | `REQ-SEC-033` |
| `limit.sec_policy_profiles_max` | `16` | profiles | `REQ-SEC-033` |

### type:PermissionCommand — Payload enum of the `permission` namespace

- **Owner:** SEC

One variant per `cmd:permission.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PermissionCommand {
    Grant { actor: ActorId, capability: String, scope: ScopeArg },
    Revoke { actor: ActorId, capability: String, scope: ScopeArg },
    RevokeAll { actor: ActorId },
    ApplyProfile { actor: ActorId, profile: String, scope: ScopeArg },
    SetPolicy { policy: GrantPolicy },
}
```

### cmd:permission.grant — Grant one capability at a scope

- **Satisfies:** REQ-SEC-004, REQ-SEC-005
- **Gating:** REQ-SEC-002, REQ-SEC-003, REQ-SEC-004, REQ-SEC-005, REQ-SEC-008, REQ-SEC-009, REQ-SEC-033, REQ-SEC-037
- **Effects:** none
- **Limits:** limit.sec_grants_per_actor_max
- **Generator:** gen.PermissionGrant
- **Payload:** `{ actor: ActorId, capability: String, scope: ScopeArg }`. `capability` is the canonical text (capabilities.md §8.1).
- **Result:** `{ "granted": true, "changed": bool, "revision": u64 }`. `changed = false` when the grant already existed (rule G1).
- **Errors:** `err:permission.invalid_capability` (an unknown text, or a `host.*` capability, which no grant carries, rule G4); `err:permission.invalid_scope`; `err:permission.actor_not_found` (the actor has no `ActorPermissions` entry and is not `Host`/`Human`); `err:permission.actor_is_base` (the target is `Host` or `Human`); `err:permission.denied` (the caller is an `Agent`, rule G2(a), or is not `Host`/`Human` and lacks covering `Write(permission)`); `err:permission.limit_exceeded` (1024 grants per actor, 256 actors); `err:permission.invalid_name` (actor id syntax or a reserved name).
- **Undo:** None. Session state only (grants.md §3). No revision unless `changed`.
- **Surfaces:** UI: the Grant control of `ui:panel.agent_permissions` (user actor only; the scope is picked from the document scopes, `frontend/panels/agent-permissions.md` Controls, REQ-UI-803); MCP: `permission_grant`, generated from the command (ADR-0010); CLI: `eidovra permission grant --actor <a> --capability <c> --scope <s>` (AUTO).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ capability.parses(Capability)` | `err:permission.invalid_capability` | `REQ-SEC-005` |
| 2 | `\+ name.valid(ActorArg)` | `err:permission.invalid_name` | `REQ-SEC-037` |
| 3 | `permission.caller_denied(State, Actor, Scope)` | `err:permission.denied` | `REQ-SEC-002`, `AC-SEC-002.4` |
| 4 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-005` |
| 5 | `actor.is_base(State, ActorArg)` | `err:permission.actor_is_base` | `REQ-SEC-005` |
| 6 | `capability.is_host(Capability)` | `err:permission.invalid_capability` | `REQ-SEC-004` |
| 7 | `scope.invalid(State, ActorArg, Scope)` | `err:permission.invalid_scope` | `REQ-SEC-003` |
| 8 | `permission.over_ceiling(State, ActorArg, Capability, Scope, limit.sec_grants_per_actor_max)` | `err:permission.limit_exceeded` | `REQ-SEC-033` |
| 9 | `permission.is_held(State, ActorArg, Capability, Scope)` | `ok(State, GrantReceipt(false, permission.revision(State)), [])` | `REQ-SEC-005`, `AC-SEC-008.1` |
| 10 | `true` | `ok(permission.granted_state(State, ActorArg, Capability, Scope), GrantReceipt(true, permission.next_revision(State)), [])` | `REQ-SEC-005`, `AC-SEC-008.1` |

`capability.parses(Capability)` holds when the text is one of the canonical forms of capabilities.md section 8.1 (`Capability::parse` accepts it); an unknown text is refused before any state is read.

`name.valid(ActorArg)` holds when the text of `ActorArg` matches the actor syntax of `commands.md` section 2.1 and is not a reserved name (capabilities.md section 3.1).

`permission.caller_denied(State, Actor, Scope)` holds when `Actor` is an `Agent`, whatever it holds (G2(a)), or is neither `Host` nor `Human` and holds no grant of `Write(permission)` covering `Scope` (authorize step 4). Authorization runs before the command's own checks (REQ-ARCH-047, AC-SEC-002.4).

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

`capability.is_host(Capability)` holds for a `host.*` capability. No grant carries one (G4): a `host.*` capability is held only as a base right of `Host` (and of `Human` where capabilities.md section 3.2 says so), so a command that names it is refused as a capability that cannot be granted, with `err:permission.invalid_capability`; base actors are refused by the row before it.

`scope.invalid(State, ActorArg, Scope)` holds when `Scope` names a project, document or branch that does not exist, or is `Host` for an `Agent` target (G9).

`permission.over_ceiling(State, ActorArg, Capability, Scope, N)` holds when the grant is new (no grant with the same key) and `ActorArg` already holds `N` grants. `permission.is_held` holds when the key is present: a no-op with `changed = false` and no revision change (G1). `permission.granted_state` adds the grant with source `Manual` and advances the revision by one. `permission.revision(State)` is the session permission revision and `permission.next_revision(State)` that value plus one. The receipt's `granted` field is always `true`. The checks run in the order of the rows: the capability text and the actor name are validated before any state is read, and `authorize` runs before the table is read (REQ-ARCH-047, AC-SEC-002.4), so an unauthorized caller always gets `err:permission.denied` first; then the actor, the host capability, the scope, the ceiling and the held grant. The two audit codes apply to every `permission.*` command after this table and are not rows (REQ-SEC-009).

The generator of the property criteria AC-SEC-008.1 and AC-SEC-009.1 draws the payload only (valid and invalid); the caller and the state are built by the test, which passes in `Known`, the (project, document, branch) triples that exist in its state. `gen.ActorId`, `gen.CapabilityText` and `gen.ScopeArg` are defined in `capabilities.md` section 8.3.

```noema gen.PermissionGrant
def gen.PermissionGrant :: u64 -> u64 -> array(scope_triple) -> permission_grant.
gen.PermissionGrant(Seed, Case, Known) :=
    PermissionGrant(gen.ActorId(seed.derive(Seed, "actor"), Case),
                    gen.CapabilityText(seed.derive(Seed, "capability"), Case),
                    gen.ScopeArg(seed.derive(Seed, "scope"), Case, Known)).
```

### cmd:permission.revoke — Revoke one exact grant

- **Satisfies:** REQ-SEC-005, REQ-SEC-039
- **Gating:** REQ-SEC-002, REQ-SEC-003, REQ-SEC-005, REQ-SEC-008, REQ-SEC-009, REQ-SEC-039
- **Effects:** none
- **Limits:** none
- **Generator:** gen.PermissionRevoke
- **Payload:** `{ actor: ActorId, capability: String, scope: ScopeArg }` (exact match of the grant key).
- **Result:** `{ "revoked": true, "revision": u64 }`.
- **Errors:** `err:permission.invalid_capability`; `err:permission.grant_not_found`; `err:permission.actor_not_found`; `err:permission.actor_is_base`; `err:permission.denied` (the caller is an `Agent` whose `write.permission` scope does not cover the `scope` argument, rule G2(b), or it holds no `write.permission`); `err:permission.invalid_scope`.
- **Undo:** None (session state).
- **Surfaces:** UI: `ui:menu.tools.agent_revoke` (Tools menu; the form takes the actor and the exact grant chosen from `qry:permission.actor`, `frontend/application-shell/menus-tools-window-settings-help.md` section 6); the per-row Revoke of `ui:panel.agent_permissions` (`frontend/panels/agent-permissions.md`); the Revoke control of the MCP activity workspace (`frontend/workspaces/mcp-activity.md` section 7.4). All three are enabled for the user actor only (REQ-UI-803) and are the controls that REQ-SEC-039 verifies. MCP: `permission_revoke`; CLI: `eidovra permission revoke`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ capability.parses(Capability)` | `err:permission.invalid_capability` | `REQ-SEC-005` |
| 2 | `permission.caller_denied_revoke(State, Actor, Scope)` | `err:permission.denied` | `REQ-SEC-002`, `REQ-SEC-039` |
| 3 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-005` |
| 4 | `actor.is_base(State, ActorArg)` | `err:permission.actor_is_base` | `REQ-SEC-005` |
| 5 | `scope.invalid(State, ActorArg, Scope)` | `err:permission.invalid_scope` | `REQ-SEC-003` |
| 6 | `\+ permission.has_grant(State, ActorArg, Capability, Scope)` | `err:permission.grant_not_found` | `REQ-SEC-039` |
| 7 | `true` | `ok(permission.revoked_state(State, ActorArg, Capability, Scope), RevokeReceipt(permission.next_revision(State)), [])` | `REQ-SEC-039`, `AC-SEC-039.1` |

`capability.parses(Capability)` holds when the text is one of the canonical forms of capabilities.md section 8.1 (`Capability::parse` accepts it); an unknown text is refused before any state is read.

`permission.caller_denied_revoke(State, Actor, Scope)` holds when `Actor` is an `Agent` whose `Write(permission)` does not cover `Scope`, or that holds no `Write(permission)` (G2(b)); `Host` and `Human` pass.

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

`scope.invalid(State, ActorArg, Scope)` holds when `Scope` names a project, document or branch that does not exist, or is `Host` for an `Agent` target (G9).

`permission.has_grant(State, ActorArg, Capability, Scope)` holds when the grant with exactly this key (capability and scope) is in the grants of `ActorArg`. `permission.revoked_state` removes that key and advances the revision by one; the receipt is `{revoked: true, revision}`. The checks run in the order of the rows, after `authorize` (which runs before the table is read) and the capability text check: the actor, then the scope, with the exact-key check last. The order of the codes in the Errors line is not the order of the checks.

The generator of the same criteria for this command draws the payload as `gen.PermissionGrant` does (the fields of `permission.revoke` are those of `permission.grant`).

```noema gen.PermissionRevoke
def gen.PermissionRevoke :: u64 -> u64 -> array(scope_triple) -> permission_revoke.
gen.PermissionRevoke(Seed, Case, Known) :=
    PermissionRevoke(gen.ActorId(seed.derive(Seed, "actor"), Case),
                     gen.CapabilityText(seed.derive(Seed, "capability"), Case),
                     gen.ScopeArg(seed.derive(Seed, "scope"), Case, Known)).
```

### cmd:permission.revoke_all — Revoke every explicit grant of one actor

- **Satisfies:** REQ-SEC-001, REQ-SEC-005
- **Gating:** REQ-SEC-001, REQ-SEC-002, REQ-SEC-005, REQ-SEC-008, REQ-SEC-009
- **Effects:** none
- **Limits:** none
- **Generator:** gen.PermissionRevokeAll
- **Payload:** `{ actor: ActorId }`.
- **Result:** `{ "revoked_count": u32, "changed": bool, "revision": u64 }`. `changed` is `revoked_count > 0`.
- **Errors:** `err:permission.actor_not_found`; `err:permission.actor_is_base` (the target is `Host` or `Human`, including the `host` actor); `err:permission.denied` (the caller is an `Agent`; rule G2(c)).
- **Undo:** None.
- **Surfaces:** UI: `ui:menu.tools.agent_revoke_all` (Tools menu and the agent access modal, REQ-UI-141, which issues this command with the chosen agent's actor as `actor`); the Revoke all control of `ui:panel.agent_permissions` (user actor only, after the confirmation that names the actor); the Revoke control of the MCP activity workspace for the session (`frontend/workspaces/mcp-activity.md` section 7.4); MCP: `permission_revoke_all`; CLI: `eidovra permission revoke-all`. The host calls the same command in `agent.close` (agent-sessions in MCP). After it, the next call of that agent is refused with `err:permission.denied`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `caller.is_agent(State, Actor)` | `err:permission.denied` | `REQ-SEC-002`, `REQ-SEC-005` |
| 2 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-005` |
| 3 | `actor.is_base(State, ActorArg)` | `err:permission.actor_is_base` | `REQ-SEC-005` |
| 4 | `true` | `ok(permission.revoked_all_state(State, ActorArg), RevokeAllReceipt(permission.revoked_count(State, ActorArg), permission.revision_after_revoke(State, ActorArg)), [])` | `REQ-SEC-001`, `AC-SEC-008.1` |

`caller.is_agent(State, Actor)` holds when the trust of `Actor` is `Agent`; `caller.is_base(State, Actor)` holds when it is `Host` or `Human`.

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

`permission.revoked_count(State, ActorArg)` is the number of explicit grants of `ActorArg`; `permission.revoked_all_state` removes them all. `permission.revision_after_revoke` is the revision plus one when that number is above zero and the revision otherwise, because the revision moves only when grant state changes (grants section 3). The receipt's `changed` field is `revoked_count > 0`.

The generator of the same criteria for this command draws the actor.

```noema gen.PermissionRevokeAll
def gen.PermissionRevokeAll :: u64 -> u64 -> permission_revoke_all.
gen.PermissionRevokeAll(Seed, Case) :=
    PermissionRevokeAll(gen.ActorId(seed.derive(Seed, "actor"), Case)).
```

### cmd:permission.apply_profile — Grant a profile at a scope

- **Satisfies:** REQ-SEC-001, REQ-SEC-005
- **Gating:** REQ-SEC-001, REQ-SEC-002, REQ-SEC-003, REQ-SEC-004, REQ-SEC-005, REQ-SEC-008, REQ-SEC-009, REQ-SEC-033
- **Effects:** none
- **Limits:** limit.sec_grants_per_actor_max
- **Generator:** gen.PermissionApplyProfile
- **Payload:** `{ actor: ActorId, profile: String, scope: ScopeArg }`. `profile` is a key of `GrantPolicy`.
- **Result:** `{ "granted_count": u32, "already_held_count": u32, "changed": bool, "revision": u64 }`. `changed` is `granted_count > 0`.
- **Errors:** `err:permission.unknown_profile`; `err:permission.invalid_scope` (a missing identifier, or a `host` scope for an `Agent` target, rule G9); `err:permission.actor_not_found`; `err:permission.actor_is_base`; `err:permission.denied` (the caller is an `Agent`, rule G2(a)); `err:permission.limit_exceeded`.
- **Undo:** None.
- **Surfaces:** UI: the Apply profile control of `ui:panel.agent_permissions` (user actor only, `frontend/panels/agent-permissions.md` Controls); MCP: `permission_apply_profile`; CLI: `eidovra permission apply-profile`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `caller.is_agent(State, Actor)` | `err:permission.denied` | `REQ-SEC-002`, `REQ-SEC-005` |
| 2 | `\+ policy.has_profile(State, Profile)` | `err:permission.unknown_profile` | `REQ-SEC-001` |
| 3 | `scope.invalid(State, ActorArg, Scope)` | `err:permission.invalid_scope` | `REQ-SEC-003` |
| 4 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-005` |
| 5 | `actor.is_base(State, ActorArg)` | `err:permission.actor_is_base` | `REQ-SEC-005` |
| 6 | `permission.profile_over_ceiling(State, ActorArg, Profile, Scope, limit.sec_grants_per_actor_max)` | `err:permission.limit_exceeded` | `REQ-SEC-033` |
| 7 | `true` | `ok(permission.profile_state(State, ActorArg, Profile, Scope), ProfileReceipt(permission.granted_count(State, ActorArg, Profile, Scope), permission.held_count(State, ActorArg, Profile, Scope), permission.revision_after_profile(State, ActorArg, Profile, Scope)), [])` | `REQ-SEC-001`, `AC-SEC-008.1` |

`caller.is_agent(State, Actor)` holds when the trust of `Actor` is `Agent`; `caller.is_base(State, Actor)` holds when it is `Host` or `Human`.

`policy.has_profile(State, Profile)` holds when `Profile` is a key of the `GrantPolicy` in force (`policy.current(State)`).

`scope.invalid(State, ActorArg, Scope)` holds when `Scope` names a project, document or branch that does not exist, or is `Host` for an `Agent` target (G9).

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

A profile holds no `host.*` capability, no `Write(permission)` and no `Read(permission)`: policy validation refuses such a profile (`err:permission.policy_invalid`, G4), and the caller is `Host` or `Human`, whose base rights cover the profile, so the command has no host or escalation check of its own.

`permission.profile_over_ceiling(State, ActorArg, Profile, Scope, N)` holds when the capabilities of the profile not yet granted to `ActorArg` at `Scope` would take `ActorArg` past `N` grants. `permission.granted_count` counts the new grants and `permission.held_count` the capabilities already held (G6). The state adds the new grants with source `Profile`; the revision advances by one when the count is above zero. `ProfileReceipt(granted, already_held, revision)` is the result, and its `changed` field is `granted > 0`. `policy.current(State)` is the `GrantPolicy` in force.

The generator of the same criteria for this command draws the actor, a profile name (a default profile of capabilities.md section 9 or an unknown one) and a scope.

```noema gen.PermissionApplyProfile
def gen.PermissionApplyProfile :: u64 -> u64 -> array(scope_triple) -> permission_apply_profile.
gen.PermissionApplyProfile(Seed, Case, Known) :=
    PermissionApplyProfile(gen.ActorId(seed.derive(Seed, "actor"), Case),
                           rand.pick(seed.derive(Seed, "profile"), Case, ["author", "reviewer", "exporter", "bridge", "nonesuch"]),
                           gen.ScopeArg(seed.derive(Seed, "scope"), Case, Known)).
```

### cmd:permission.set_policy — Replace the profile policy

- **Satisfies:** REQ-SEC-001
- **Gating:** REQ-SEC-001, REQ-SEC-002, REQ-SEC-008, REQ-SEC-009
- **Effects:** none
- **Limits:** limit.sec_policy_profiles_max
- **Generator:** gen.PermissionSetPolicy
- **Payload:** `{ policy: GrantPolicy }` as JSON `{"profiles": {"<name>": ["<capability>", ...]}}`.
- **Result:** `{ "profiles": u32, "changed": bool, "revision": u64 }`. `changed` is true when the policy differs from the one in force; `revision` is the revision in force, which this command never advances (a policy change advances the revision only when the set of grants changes, and this command changes no grant; grants.md §3).
- **Errors:** `err:permission.policy_invalid` (unknown capability text, empty profile name, more than 16 profiles, or a profile containing any `host.*` capability, `Write(permission)` or `Read(permission)`); `err:permission.denied` (caller is not `Human` or `Host`: agents cannot change the policy).
- **Undo:** None.
- **Surfaces:** UI: the Policy menu of `ui:panel.agent_permissions` (user actor only, `frontend/panels/agent-permissions.md` Controls); the preferences dialog of UI does not issue this command: it writes the policy file that the boundary loads and validates with this rule (`audit-and-secrets.md` section 3); MCP: `permission_set_policy`; CLI: `eidovra permission set-policy --file <path>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ caller.is_base(State, Actor)` | `err:permission.denied` | `REQ-SEC-002`, `REQ-SEC-001` |
| 2 | `permission.policy_invalid(Policy, limit.sec_policy_profiles_max)` | `err:permission.policy_invalid` | `REQ-SEC-001` |
| 3 | `true` | `ok(policy.replaced_state(State, Policy), PolicyReceipt(map.size(policy.profiles(Policy)), policy.differs(State, Policy), permission.revision(State)), [])` | `REQ-SEC-001` |

`caller.is_base(State, Actor)` holds when the trust of `Actor` is `Host` or `Human`; agents cannot change the policy.

`permission.policy_invalid(Policy, N)` holds when `Policy` names an unknown or non-canonical capability text, has an empty profile name, has more than `N` profiles, or has a profile containing a `host.*` capability, `Write(permission)` or `Read(permission)`. `policy.profiles(Policy)` is the map of profile names to capability lists. `policy.differs(State, Policy)` holds when `Policy` is not the policy in force. `policy.replaced_state` sets the policy in force and changes no grant. The receipt's `changed` field is `policy.differs(State, Policy)` and its `revision` field is `permission.revision(State)`, unchanged: the revision advances only when the set of grants changes, and replacing the policy changes no grant (existing grants are not rewritten).

The generator of the same criteria for this command draws a policy of 0 to 17 profiles (one more than `limit.sec_policy_profiles_max`, so the refusal is drawn) with 0 to 4 capability texts each, valid and invalid; profile names are distinct by construction.

```noema gen.PermissionSetPolicy
def gen.PermissionSetPolicy :: u64 -> u64 -> permission_set_policy.
gen.PermissionSetPolicy(Seed, Case) :=
    PermissionSetPolicy(
        array.tabulate(rand.range(seed.derive(Seed, "profiles"), Case, 0, 17), I,
            Profile(str.concat("p", str.of_u64(I)),
                    array.tabulate(rand.range(seed.derive(Seed, "capability_count", I), Case, 0, 4), J,
                        gen.CapabilityText(seed.derive(Seed, "capability", I * 8 + J), Case))))).
```

## 3. Queries

### type:PermissionQuery — Payload enum of the `permission` namespace

- **Owner:** SEC

One variant per `qry:permission.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PermissionQuery {
    Actor { actor: ActorId },
    Check { actor: ActorId, capability: String, document: Option<Id<Document>>, branch: Option<BranchId> },
    Policy,
}
```

### qry:permission.actor — Read one actor's trust and grants

- **Satisfies:** REQ-SEC-006
- **Gating:** REQ-SEC-006, REQ-SEC-025
- **Limits:** none
- **Parameters:** `{ actor: ActorId }`.
- **Result:** `{ "actor": ActorId, "trust": "host"|"human"|"agent"|"none", "grants": [ { "capability": String, "scope": ScopeRecord, "source": {...} } ] }`, grants in `Ord` order.
- **Errors:** `err:permission.actor_not_found`; `err:permission.denied` (a caller other than the named actor, lacking `Read(permission)` at Host scope; an `Agent` caller can always read its own actor, see capabilities.md §4.6 and grants.md §5).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ActorArg \== Actor and \+ permission.caller_reads(State, Actor)` | `err:permission.denied` | `REQ-SEC-006` |
| 2 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-006` |
| 3 | `true` | `ok(permission.actor_view(State, ActorArg))` | `REQ-SEC-006` |

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

`permission.caller_reads(State, Actor)` holds when `Actor` holds `Read(permission)` at Host scope. An agent may always read its own actor, which is the first branch of the first row. `permission.actor_view(State, ActorArg)` is `{actor, trust, grants}`: the trust class and the grants in `Ord` order, each with its capability, scope record and source.

### qry:permission.check — Decide one permission without acting

- **Satisfies:** REQ-SEC-002
- **Gating:** REQ-SEC-002, REQ-SEC-003, REQ-SEC-006, REQ-SEC-025
- **Limits:** none
- **Parameters:** `{ actor: ActorId, capability: String, document: Option<Id<Document>>, branch: Option<BranchId> }` (requires `document`).
- **Result:** `{ "allowed": bool, "reason": "granted"|"base_right"|"no_grant"|"scope"|"host_only" }`. `granted` is a grant that covers the target; `base_right` is a `Host` or `Human` base right; `no_grant` is no grant of the capability; `scope` is a grant of the capability whose scope does not cover the target; `host_only` is a `host.*` capability requested for an actor that is not `Host` or `Human`. The decision is the one `authorize_query` would make for a query with that target.
- **Errors:** `err:permission.invalid_capability`; `err:permission.actor_not_found`; `err:permission.invalid_scope` (a `branch` without a `document`, or a branch not on that document).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ capability.parses(Capability)` | `err:permission.invalid_capability` | `REQ-SEC-006` |
| 2 | `actor.not_found(State, ActorArg)` | `err:permission.actor_not_found` | `REQ-SEC-006` |
| 3 | `option.is_some(Branch) and (\+ option.is_some(Document) or \+ branch.on_document(State, Document, Branch))` | `err:permission.invalid_scope` | `REQ-SEC-003`, `REQ-SEC-006` |
| 4 | `true` | `ok(permission.decision(State, ActorArg, Capability, Document, Branch))` | `REQ-SEC-002`, `REQ-SEC-006` |

`capability.parses(Capability)` holds when the text is one of the canonical forms of capabilities.md section 8.1 (`Capability::parse` accepts it); an unknown text is refused before any state is read.

`actor.not_found(State, ActorArg)` holds when `ActorArg` has no `ActorPermissions` entry and is neither `Host` nor `Human`; `actor.is_base(State, ActorArg)` holds when its trust is `Host` or `Human`. The two are exclusive.

`option.is_some(X)` holds when `X` is `Some(_)`. `branch.on_document(State, Document, Branch)` holds when the document named by `Document` has the branch `Branch` (PER). `permission.decision(State, ActorArg, Capability, Document, Branch)` is `PermissionDecision(allowed, reason)`, with reason `granted`, `base_right`, `no_grant`, `scope` or `host_only`, as `authorize_query` decides a query with that target (grants section 5).

### qry:permission.policy — Read the profile policy

- **Satisfies:** REQ-SEC-001
- **Gating:** REQ-SEC-001, REQ-SEC-006
- **Limits:** none
- **Parameters:** none.
- **Result:** `GrantPolicy` JSON.
- **Errors:** none beyond the query's common errors (ARCH).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(policy.current(State))` | `REQ-SEC-001` |

`policy.current(State)` is the `GrantPolicy` in force, as JSON `{"profiles": {...}}`.

## 4. Command and query surface rule

Every `permission.*` command is listed in `traceability/commands.md` (generated) with its surfaces. MCP tools are
generated per ADR-0010 under the names of §7. CLI names are AUTO's; they are listed here so the surface is traceable.

## 5. Error codes

Every code of this area is in the `permission` namespace (contracts §9.1). Decoders and parsers refuse with the code of
their owning area (for example `sprite.format_limit_exceeded`); SEC requires the mapping in
[resource-limits.md](resource-limits.md) §5 and does not define those codes. The HTTP column applies to the host edge
(host-hardening.md §3); a command or query refusal from the core is carried in a JSON-RPC result with HTTP status 200.

| Code | HTTP | Condition | Details keys |
|---|---|---|---|
| `err:permission.denied` | 200 (command), 200 (query) | A required permission is not held, an identifier does not resolve for an `Agent`, or a permission command's own gate refuses the caller | none: no details and no path reach the caller (rulings-r1 R2.3, ADR-1018); the capability text and the transaction index path are recorded in the `AuthorizationDenied` audit record |
| `err:permission.invalid_capability` | 200 | Capability text is not one of the canonical forms of capabilities.md §8.1, or `permission.grant` names a `host.*` capability, which no grant carries (rule G4) | `text` (at most 40 bytes, truncated with `…`) |
| `err:permission.invalid_scope` | 200 | A `ScopeArg` names a project, document or branch that does not exist; a `host` scope for an `Agent` target (G9); a targetless query by an `Agent` (`missing = "document"`) | `scope_kind`, `missing` (`project`, `document`, `branch` or `document` for a targetless query) |
| `err:permission.actor_is_base` | 200 | A grant, revoke or profile application names an actor of trust `Host` or `Human`, which holds its rights as base rights | `actor` |
| `err:permission.actor_not_permitted` | 200 (CLI: the refusal exit code of AUTO) | A run asks to act as an actor that its connection's trust class may not hold (ADR-1010, ADR-1017); no CLI option names an actor (ADR-0811), and the in-process SDK client's actor (`sdk`) is checked the same way | `actor` |
| `err:permission.grant_not_found` | 200 | `revoke` of a grant key that is not present | `capability`, `scope_kind` |
| `err:permission.actor_not_found` | 200 | Actor id has no permission entry and is not `Host`, `Human` or a reserved name of capabilities.md §3.1 | `actor` |
| `err:permission.unknown_profile` | 200 | Profile name not in `GrantPolicy` | `profile` |
| `err:permission.policy_invalid` | 200 | Policy fails its schema (§2 `set_policy`) or the validation of the preference file | `field` |
| `err:permission.invalid_name` | 200 | Actor or profile name fails its syntax, or is a reserved name for an agent id (REQ-SEC-037) | `field`, `reason` (`syntax` or `reserved`) |
| `err:permission.limit_exceeded` | 200 | A ceiling of resource-limits.md §2.5 or §4 would be exceeded | `limit`, `actual` |
| `err:permission.token_invalid` | 401 | No token matches, a wrong token, a token of a closed session, or a second `Authorization` header (host-hardening.md §2.2, T4) | none (the token is never echoed) |
| `err:permission.token_expired` | 401 | Pairing token past its deadline, or agent token past its idle expiry (host-hardening.md §2.3) | `expired_at_ms` (monotonic ms, metadata) |
| `err:permission.token_used` | 401 | One-shot pairing token already consumed | none |
| `err:permission.origin_refused` | 403 | `Origin` header present and not in the allowlist, or a WebSocket handshake origin differs from the pair frame origin | `origin_present` (bool) |
| `err:permission.host_refused` | 403 | `Host` header not in the allowlist (DNS rebinding guard) | none |
| `err:permission.replay_detected` | bridge refusal frame, then close 4400 on a gap | Bridge frame sequence number not equal to `last_seq + 1` | `last_seq`, `given_seq` |
| `err:permission.bind_refused` | process exit 6 | Configured listen address is not a loopback address | `address_class` (`unspecified`, `private`, `public`) |
| `err:permission.path_refused` | 200 (command), 400 (file frame) | Export or project path fails containment (filesystem-scope.md §2) | `field`, `rule` (`F-SEC-01`… of filesystem-scope.md) |
| `err:permission.content_type_refused` | 415 | Request body content type is not `application/json` for a JSON endpoint | `content_type_present` (bool) |
| `err:permission.audit_unavailable` | 503 (edge); 200 (command or stdio call) | Rule A6: an audit append failed. The refused request or call is answered with this code and changes no state; new bridge and HTTP requests get 503 and stdio calls get the code in their result, until an append succeeds. Condition "every command" | none |
| `err:permission.audit_record_too_large` | 200 | Rule A2: a security record exceeds 16 KiB at construction. The command that would record it is refused, changes no state, and writes no partial record. Condition "every command" | `limit` (16384) |

Messages for every code above are fixed English strings in the error catalogue of ARCH (`CommandError::message`). An unauthorized caller receives `err:permission.denied` with that message and no other content (ADR-1018). They
never contain a file system path outside the project, a token, a token hash, or an origin other than the one echoed in
`origin_present`, which is a boolean (contracts §16; REQ-SEC-025).

## 6. Requirements

### REQ-SEC-008 — Permission commands are session-only and atomic
- **Statement:** Every `permission.*` command either applies completely or changes nothing, changes only `session.permissions`, writes no revision or undo entry, and is committed only after its audit record is durable.
- **Priority:** must

#### AC-SEC-008.1 — Atomicity and scope of change
- **Criterion:** For 1,000 random permission commands (valid and invalid), the state after a refusal equals the state before in 1,000 of 1,000 cases; after success, every field of `AppState` other than `session.permissions` is byte-identical (canonical encoding) in 1,000 of 1,000 cases, and the number of persisted project revisions is unchanged (the count of revisions of the project store, not the field `session.permissions.revision`, which is part of `session.permissions` and advances when grants change, grants.md §3). Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, permission_command_case,
        (holds(is_err(transition(state(C), envelope(C))))
         => holds(apply.state_after(state(C), envelope(C)) == state(C)))
        & (holds((\+ is_err(transition(state(C), envelope(C)))))
           => holds(canonical_encoding(state_without_permissions(apply.state_after(state(C), envelope(C)))) == canonical_encoding(state_without_permissions(state(C)))
                    and persistence.project_revision_count(apply.state_after(state(C), envelope(C))) == persistence.project_revision_count(state(C))))).
evidence := sampled(gen.PermissionCommandCase, 1000).
```

#### AC-SEC-008.2 — Append failure leaves the grant absent
- **Criterion:** For 200 `permission.grant` commands with the audit append forced to fail (a denying audit adapter), each returns `err:permission.audit_unavailable` with HTTP status 503 (rule A6) or, on a stdio call, the same code in its result, and afterwards `grants` of the actor are identical to the state before the command in 200 of 200 cases. After the append succeeds, the same command applies the grant once in 200 of 200 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "permission.grant"), fixture("audit_adapter", "denying")].
do := [each_command_submitted, audit_append_restored, each_command_submitted_again].
expect := [refusal_code == "permission.audit_unavailable", http_status_of_http_calls == 503, stdio_result_code == "permission.audit_unavailable",
           actor_grants_identical_to_before_command == 200, grant_applied_once_after_append_succeeds == 200].
```

### REQ-SEC-009 — Permission commands carry the error codes they can return
- **Statement:** Each `permission.*` command returns only codes listed in its `Errors` field and in §5. The two audit codes of §5 whose condition is "every command" (`err:permission.audit_unavailable`, `err:permission.audit_record_too_large`) apply to every `permission.*` command and need no `Errors` entry.
- **Priority:** must

#### AC-SEC-009.1 — Error sets match
- **Criterion:** For 3,000 random inputs per command, every returned `err:permission.*` code is in the command's `Errors` list or is one of the two audit codes of §5; zero exceptions. Codes outside §5 never occur.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, permission_command_kind, all(P, state_envelope_pair,
        all(C, str,
            holds(array.any(permission_error_codes(transition(state(P), envelope(P))), Same(C)))
            => holds((array.any(errors_of(K), Same(C)) or array.any(["permission.audit_unavailable", "permission.audit_record_too_large"], Same(C)))
                     and array.any(error_catalogue("permission"), Same(C)))))).
evidence := sampled_each(gen.PermissionPairOfCommand, 3000).
```

### REQ-SEC-038 — Merges and destructive confirmations need their own rights
- **Statement:** A `cmd:branch.merge` command needs `branch.merge` on its destination branch, and a command whose payload has `confirmed = true` needs `destructive.confirm` on each of its targets (ADR-1017). No profile holds `branch.merge`. Only the opt-in `trusted` profile (ADR-1168) holds `destructive.confirm`, so an agent reaches either right only when a human grants it.
- **Priority:** must

#### AC-SEC-038.1 — Destructive confirmation needs its right
- **Criterion:** For 500 generated commands carrying `confirmed = true` and issued by an `Agent` that holds their other permissions but not `destructive.confirm`, each returns `err:permission.denied` and changes no state in 500 of 500 cases; the same commands from `user` and `cli` pass authorization in 500 of 500 cases; and of the profiles of capabilities.md §9, the 4 profiles other than `trusted` contain no `destructive.confirm` in 4 of 4 cases, and `trusted` contains it in 1 of 1 case.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_envelope_pair,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and apply.state_after(state(P), envelope(P)) == state(P))
        & all(A, str,
              holds(array.any(["user", "cli"], Same(A)))
              => holds((\+ is_err(authorize(state(P), envelope.with_actor(envelope(P), A)))))))
    & all(N, str,
        holds(array.any(["author", "reviewer", "exporter", "bridge", "trusted"], Same(N)))
        => holds(array.any(profile_capabilities(N), Same(DestructiveConfirm())) == (N == "trusted"))).
evidence := [sampled(gen.ConfirmedAgentCommandPair, 500), exhaustive].
```

#### AC-SEC-038.2 — Merge needs its right
- **Criterion:** For 300 generated `cmd:branch.merge` commands from an `Agent` that holds `write.branch` on the destination branch but not `branch.merge`, each returns `err:permission.denied` and changes no branch head in 300 of 300 cases; with `branch.merge` granted on the destination branch, each command proceeds to the merge's own checks in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_envelope_pair,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and branch_heads(apply.state_after(state(P), envelope(P))) == branch_heads(state(P))))
    & all(P, state_envelope_pair,
        holds((\+ is_err(authorize(state(P), envelope(P)))))).
evidence := [sampled(gen.MergeCommandWithoutRightPair, 300), sampled(gen.MergeCommandWithRightPair, 100)].
```

### REQ-SEC-039 — A human revokes one grant from the UI

- **Statement:** The user actor removes one exact grant of an agent actor from the UI, through `ui:menu.tools.agent_revoke` or the per-row Revoke of `ui:panel.agent_permissions`, and the removed grant is refused from the next call that needed it. The same controls are disabled for every other actor.
- **Priority:** must

#### AC-SEC-039.1 — The user actor revokes one grant from the UI
- **Criterion:** For 100 scripted sessions with an agent holding 2 to 8 grants, activating `ui:menu.tools.agent_revoke` with one chosen grant, and separately the per-row Revoke of `ui:panel.agent_permissions` for the same grant, each under the user actor, issues exactly 1 `cmd:permission.revoke` whose `actor`, `capability` and `scope` equal that grant, leaves every other grant of the agent in place, and makes the next call that needed the revoked grant fail with `err:permission.denied`; in 100 of 100 sessions. With an agent actor selected, both controls are disabled and activating them sends zero envelopes, in 100 of 100 sessions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "scripted_session"), fixture("agent_grants", [2, 8]), fixture("selected_actor", "user")].
do := [click("ui:menu.tools.agent_revoke"), type(chosen_grant), click("ui:panel.agent_permissions", "row_revoke"),
       call_needing_chosen_grant_submitted, fixture("selected_actor", "agent"), click("ui:menu.tools.agent_revoke"), click("ui:panel.agent_permissions", "row_revoke")].
expect := [issued_commands_by_menu == [cmd:permission.revoke(agent_actor, chosen_capability, chosen_scope)],
           issued_commands_by_row_revoke == [cmd:permission.revoke(agent_actor, chosen_capability, chosen_scope)],
           other_grants_of_agent_in_place == true,
           next_call_needing_grant == Err("permission.denied"),
           sessions_passing == 100,
           controls_disabled_for_agent_actor == true,
           envelopes_sent_for_agent_actor == 0,
           sessions_with_controls_disabled == 100].
```

### REQ-SEC-040 — The `trusted` profile is opt-in, human-granted and audited

- **Statement:** The `trusted` profile of ADR-1168 (capabilities.md §9) holds `destructive.confirm` and `history.rewrite` in addition to `author`. Only a `Host` or `Human` actor grants it, per agent session, and it is never a default. An agent holding it may set `confirmed = true` (grants.md G10) and make history rewrites, and every such accepted call is audit-logged (audit-and-secrets.md rule C8). An agent never grants it to itself, and the refusals of grants.md G2, G8b, G9 and G11 hold for it. The owner's revocation takes effect on the next call.
- **Priority:** must

#### AC-SEC-040.1 — A trusted agent's confirmed call is accepted and audited
- **Criterion:** For 500 generated commands carrying `confirmed = true`, issued by an `Agent` whose session holds `destructive.confirm` from `trusted` and the command's other rights at a covering scope, each is accepted and executed in 500 of 500 cases; and each accepted call appends exactly one `TrustedCall` record whose `session` and outer `actor` are the agent's ActorId, whose `command` is the command's canonical id and whose `profile` is `trusted`, in 500 of 500 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, "confirmed_command"), fixture("agent_session", ["profile:trusted", "other_rights:covering_scope"])].
do := [each_command_submitted].
expect := [commands_accepted_and_executed == 500,
           trusted_call_records_appended_per_accepted_call == 1,
           appended_record == TrustedCall(agent_actor_id, canonical_command_id, "trusted"),
           appended_record_outer_actor == agent_actor_id,
           records_matching_in_cases == 500].
```

#### AC-SEC-040.2 — An author agent's confirmed call is refused
- **Criterion:** For 500 generated commands carrying `confirmed = true`, issued by an `Agent` whose session holds the `author` profile (no `destructive.confirm`), each returns `err:permission.denied` with no details and changes no state in 500 of 500 cases, and appends no `TrustedCall` record.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, "confirmed_command"), fixture("agent_session", "author")].
do := [each_command_submitted].
expect := [results == Err("permission.denied"), error_details == None(), state_unchanged_cases == 500, refused_cases == 500, trusted_call_records_appended == 0].
```

#### AC-SEC-040.3 — An agent cannot apply trusted to itself
- **Criterion:** For 300 generated `cmd:permission.apply_profile` commands from an `Agent` naming the profile `trusted`, at any scope and for its own actor or another, each returns `err:permission.denied` and changes no grant in 300 of 300 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_envelope_pair,
        holds(transition(state(P), envelope(P)) == Err("permission.denied")
              and permission_grants(apply.state_after(state(P), envelope(P))) == permission_grants(state(P)))).
evidence := sampled(gen.AgentApplyTrustedCommandPair, 300).
```

#### AC-SEC-040.4 — A Host or Human grants trusted per session
- **Criterion:** For 200 `cmd:permission.apply_profile` commands naming `trusted`, issued by `host` or `user` at a `Project`, `Document` or `Branch` scope of an existing agent session, each is applied in 200 of 200 cases, after which the session holds `destructive.confirm` and `history.rewrite` at that scope and no other session holds them.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "permission.apply_profile_trusted"), fixture("issuers", ["host", "user"]), fixture("scope_kinds", ["Project", "Document", "Branch"]), fixture("agent_session", "existing")].
do := [each_command_submitted].
expect := [commands_applied == 200,
           capabilities_added_at_command_scope == [DestructiveConfirm(), HistoryRewrite()],
           other_sessions_gaining_either == 0].
```

#### AC-SEC-040.5 — Revocation takes effect on the next call
- **Criterion:** For 100 agent sessions holding `trusted`, `user` revokes `destructive.confirm` for the session with one `cmd:permission.revoke`; the next `confirmed = true` call of that session returns `err:permission.denied` and changes no state in 100 of 100 cases, and a `confirmed = true` call of the same session made before the revoke is accepted in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "agent_session_holding_trusted")].
do := [confirmed_call_submitted, issued_by("user", cmd:permission.revoke(session_actor, "destructive.confirm", session_scope)), confirmed_call_submitted].
expect := [call_before_revoke_accepted == 100, call_after_revoke == Err("permission.denied"), refused_cases == 100, state_unchanged_after_refused_call == 100].
```

## 7. Surfaces summary

Every command of this namespace has a native UI control in version 1, and each control is enabled for the user actor only; an agent actor sees the same rows with the controls disabled and sends no command (REQ-UI-803, `frontend/panels/agent-permissions.md`). The native UI issues these commands:

- `cmd:permission.grant`: the Grant control of `ui:panel.agent_permissions`.
- `cmd:permission.revoke`: `ui:menu.tools.agent_revoke`, the per-row Revoke of `ui:panel.agent_permissions`, and the Revoke control of the MCP activity workspace.
- `cmd:permission.revoke_all`: `ui:menu.tools.agent_revoke_all`, the Revoke all control of `ui:panel.agent_permissions`, and the Revoke control of the MCP activity workspace for the session.
- `cmd:permission.apply_profile`: the Apply profile control of `ui:panel.agent_permissions`.
- `cmd:permission.set_policy`: the Policy menu of `ui:panel.agent_permissions`.

The preferences dialog writes the policy file that the boundary loads and validates with rule `set_policy`, and does not issue `cmd:permission.set_policy` itself. The `qry:permission.actor` rows that the panel and the workspace show are read through that query.


| Command | MCP tool | CLI |
|---|---|---|
| `permission.grant` | `permission_grant` | `eidovra permission grant` |
| `permission.revoke` | `permission_revoke` | `eidovra permission revoke` |
| `permission.revoke_all` | `permission_revoke_all` | `eidovra permission revoke-all` |
| `permission.apply_profile` | `permission_apply_profile` | `eidovra permission apply-profile` |
| `permission.set_policy` | `permission_set_policy` | `eidovra permission set-policy` |
| `qry:permission.actor` | `permission_actor` | `eidovra permission show` |
| `qry:permission.check` | `permission_check` | `eidovra permission check` |
| `qry:permission.policy` | `permission_policy` | `eidovra permission policy` |
