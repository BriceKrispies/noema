# MCP permissions, authentication and threat model

Owner: MCP. Index: [index.md](index.md). Binding: SEC owns `type:Capability`, `type:CapabilityGrant`,
`type:Permission`, `cmd:permission.*`, `qry:permission.*` and the grant policy (security/capabilities.md).
This file states how MCP uses them. Decisions: [ADR-0804](../decisions/ADR-0804.md) (capability names and
host authentication), [ADR-0809](../decisions/ADR-0809.md) (bootstrap actor, session-required rule, no child
sessions), [ADR-0812](../decisions/ADR-0812.md) (render preview is command-backed; destructive tools need an
explicit host preference). [ADR-0813](../decisions/ADR-0813.md) and [ADR-0814](../decisions/ADR-0814.md) record the
corrections to the browser access rules and to tool and command naming. Rulings R7.2 and R2.2 of
[rulings-r1](../architecture/rulings-r1.md) bind §2 and §3.

## 1. Two layers of authority and the bootstrap actor

| Layer | Identifies | Established by | Grants |
|---|---|---|---|
| Connection | The local client (stdio child, or HTTP client holding the bearer token, or the browser bridge) | The host (stdio: the launching process; HTTP: `Authorization: Bearer`, §4) | Access to the MCP endpoint. A connection has no ActorId of its own |
| Agent session | The agent identity doing work (`agent-<24 hex>`, agent-sessions.md §2.1) | `agent_open` (agent-sessions.md §3.1) | The `granted` set of §3 and the session's branch |

**Bootstrap actor.** A connection that holds no agent session acts as the reserved actor `bootstrap` (security/capabilities.md
§3.1: trust none, no grants, the `Bootstrap` connection kind of host-hardening.md §2.1). It is never granted anything and
has no ReplicaId. Its one permitted command is `cmd:agent.open`, authorized by rule G8b with the profile name that the host
copies from the connection policy entry (§3.4; rule G8b, security/grants.md). `agent.open` creates the session's branch, always named
`agent/...` (agent-sessions.md §2.3), in the same transition as the session (agent-sessions.md §3.1, §8), so no grant to create
branches is given to the connection. The host process acts as the `host` actor (Host trust) for the session closes of
agent-sessions.md §3.3 and §8. The `user` actor (the human session) is never reached from MCP.

**Session-less calls.** A tool call that carries no agent session (no `Authorization` header token of an agent session, and on
stdio no session bound to the connection, agent-sessions.md §2.4) is accepted for exactly one tool,
`agent_open`, and only when the envelope actor is the bootstrap actor. Every other tool, generated or generic,
returns `err:agent.session_required` (tool-generation.md §5, step 3) before any capability check. The human
session of the host (`user`) is not reachable from MCP: it requires `host.user` (SEC §3), which no MCP
connection holds in version 1.

### REQ-MCP-042 — Only agent_open is callable without an agent session
- **Statement:** Without an agent session the only callable tool is `agent_open`, and it is authorized only by the bootstrap actor's grants of §1. An agent session presented with `agent_open` (a header token of an agent session, or a bound stdio session) is refused. A stdio connection whose session has closed holds no authority and is refused on every tool, `agent_open` included (agent-sessions.md §2.4).
- **Priority:** must

#### AC-MCP-042.1 — Session-less call matrix
- **Criterion:** For every generated and generic tool name (all of them) called without an agent session on a fresh host, the response is `err:agent.session_required` except `agent_open`, which succeeds and creates its `agent/...` branch and session in one transition. With no `host-config.json` (or no `mcp.agent_profile` and `mcp.agent_scope` keys) `agent_open` uses the defaults of §3.4. A connection policy naming a profile absent from `GrantPolicy` is answered with `err:permission.invalid_name`, and a policy value of the wrong type (§3.4) is answered with `err:permission.invalid_name` (profile) or `err:app.invalid_payload` (scope). Each refusal changes nothing. Zero deviations over the full tool list and over 100 policy states.
- **Verification:** mcp-contract (TEST-MCP-042)
- **Class:** exact

```test
kind := mcp_contract.
given := [every_generated_and_generic_tool_name, fresh_host, policy_states(100)].
do := [call_each_tool_without_session(), agent_open_default(), agent_open_with_each_policy_state()].
expect := [session_required_for_every_tool_except_agent_open == true, agent_open_result == Ok(), default_section_3_4_used_without_config == true, profile_absent_from_grant_policy == Err("permission.invalid_name"), wrong_type_profile == Err("permission.invalid_name"), wrong_type_scope == Err("app.invalid_payload"), refusals_change_nothing == true].
```

#### AC-MCP-042.2 — No opening from a session
- **Criterion:** For 200 `agent_open` calls that carry a valid agent session token of an open session in the `Authorization` header (or on a stdio connection bound to a session), every call returns `err:agent.invalid_arguments` with `field = "authorization"` and no session is created. Zero exceptions.
- **Verification:** mcp-contract (TEST-MCP-042)
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_open_calls(200), valid_token_of_open_agent_session_in_authorization_header, stdio_connection_bound_to_open_session].
do := [agent_open_each_call()].
expect := [result == Err("agent.invalid_arguments"), error_field == "authorization", sessions_created == 0].
```

#### AC-MCP-042.3 — A closed session's stdio connection has no authority
- **Criterion:** For 100 stdio connections whose session was closed (by `agent_close`, idle expiry or host shutdown), every tool of the full tool list including `agent_open` returns `err:agent.session_required`, no session is created, and no call is answered with the bootstrap actor's authority. Zero exceptions over the list and the 100 connections.
- **Verification:** mcp-contract (TEST-MCP-042)
- **Class:** exact

```test
kind := mcp_contract.
given := [stdio_connections_of_closed_sessions(100, closed_by(agent_close, idle_expiry, host_shutdown)), full_tool_list].
do := [call_every_tool_on_each_connection()].
expect := [every_tool_result == Err("agent.session_required"), sessions_created == 0, calls_answered_with_bootstrap_authority == 0].
```

## 2. Capability names used by MCP

SEC owns the capability type (security/capabilities.md §2, §8.1). MCP uses SEC names only. The capability of a
tool is computed from its registry identifier by the rules of §2.1; the table of §2.2 names the special cases.

### 2.1 Rules

| Rule | Identifier | Required capabilities (SEC names) |
|---|---|---|
| M-1 | `cmd:<ns>.<verb>` (default, SEC §4.2) | `Write(<ns>)` |
| M-2 | `cmd:history.*`, `cmd:revision.*`, `cmd:branch.*`, `cmd:project.*` with a REWRITE verb (SEC §4.2 set) | `Write(<ns>)` and `history.rewrite` |
| M-3 | `cmd:branch.fast_forward` | `write.branch` on `Branch { project, document, base_branch }` and `branch.promote` (destination branch; §3.1 installs both) |
| M-4 | `cmd:export.*` | `write.export`; with `include_unaccepted = true` also `export.unaccepted` |
| M-5 | `cmd:agent.open`, `cmd:agent.close` | `cmd:agent.open`: `write.agent`, targetless (the SEC row of capabilities.md §4.2 for `cmd:agent.open`). No session holds it. The `bootstrap` actor is authorized for it by rule G8b, which the core's `authorize` applies inside `transition` (§1, tool-generation.md §5 step 8), so the descriptor is non-empty and equal to the rule result. `cmd:agent.close`: `write.agent`, targetless (SEC §4.4); the `host` actor holds it by base rights |
| M-6 | `cmd:app.tick` | `host.clock` |
| M-7 | `cmd:effect.result` | `host.effects` |
| M-8 | `cmd:txn.apply` (generated tool `txn_apply`) | union of the children (SEC §4.5) |
| M-9 | `qry:<ns>.<noun>` | `Read(<ns>)` (SEC §4.6); `qry:agent.*` → `read.agent`; `qry:permission.*` → `read.permission`; `qry:diag.*` → `read.diag` |
| M-10 | `subscribe` and resource subscriptions | `Read(<ns>)` for the namespace of each event kind (SEC §4.6) |
| M-11 | Generic tools | union of the rules of the generated tools they compose (generic-tools.md G-3) |
| M-12 | `cmd:agent.pair_browser`, `cmd:agent.unpair_browser`, `qry:agent.bridge` (host-only, hosting.md §8) | `host.user` (Host and Human base rights, SEC §3); host-only, so no agent session sees them. Only the `user` actor holds `host.user`; the CLI and SDK actors do not (capabilities.md §3.2), so no CLI form of pairing exists (cli.md §4.5) |
| M-13 | `cmd:branch.merge` (generated tool `branch_merge`) | `write.branch` and `branch.merge` on the destination branch (SEC §8.1). `branch.merge` is not in the `author` profile |
| M-14 | Any command or query tool whose arguments carry the reserved key `confirmed` with the value `true` (tool-generation.md §3.2) | None. An agent session's envelope with `confirmed = true` is refused with `err:permission.denied` at decode step 4 unless the session holds `destructive.confirm` from the `trusted` profile (grants.md G10, amended by ADR-1168). A session of `trusted` is the only agent session that can confirm, and the key is accepted from `Host` and `Human` actors without that condition; no MCP connection is one of them |
| M-15 | `cmd:autosave.recover` (generated tool `autosave_recover`) | `write.autosave` and `write.project`. The command opens the recovered project (PER §4.2, as `cmd:project.open` with `ReadWrite`), so the rule takes the union of the composed namespaces, as M-8 does. `write.project` is in no default profile (§3.2) |
| M-16 | `cmd:autosave.probe` (tool `autosave_probe`) and `cmd:autosave.run` (tool `autosave_run`). Overrides the default of M-1 for these two identifiers | `host.clock`. Both are host-only (tool-generation.md §8; PER §8 "Host trust only"), so no agent session, CLI actor or SDK actor sees or calls them |

Host-only identifiers (`cmd:app.tick`, `cmd:effect.result`) are visible to no agent session and to no connection:
their capabilities are in no `granted` set and no bootstrap grant (tool-generation.md §8).

### 2.2 Special cases named in this area

| Tool | Required (SEC names) | Notes |
|---|---|---|
| `agent_open` | `write.agent` (targetless, rule M-5) | Session-less: no session grant is checked. The authority is the bootstrap actor's rule G8b, checked by the core in `transition`; the host applies no session filter to it (tool-generation.md §5 step 8). Only the bootstrap actor may call it (§1) |
| `agent_close` | `write.agent` | The envelope actor is the session (agent request) or `host` (sweep, shutdown), with the session named in the payload (agent-sessions.md §8, rule C-H) |
| `agent_session`, `agent_sessions` | `read.agent` | Host-answered `agent_audit` needs `read.agent` too |
| `promote` | `branch.promote`, `write.branch` | Target is the session's `base_branch` only (agent-sessions.md §7.2) |
| `render_preview` | `write.render` (cmd:render.canonical) and `read.render` (resource reads) | ADR-0812 |
| `simulate` | `write.sim` and `read.sim` | PHY `sim.*` commands are not document-targeted |
| `export` | `write.export`; plus `export.unaccepted` when `include_unaccepted` | Writes only under the export directory (§5) |
| `subscribe` | `Read(<ns>)` per subscribed kind | Events of unreadable namespaces are not delivered |
| `autosave_probe`, `autosave_run` | `host.clock` (M-16) | Trust class Host only. Host-only (tool-generation.md §8): omitted from `tools/list` for every agent session, and an agent envelope that names either tool gets `-32602`, as for an unknown tool. The `cli` and `sdk` actors do not hold `host.clock`, so they are refused too (`autosave run` in cli.md §4.5; `autosave_probe` has no CLI form) |
| `autosave_recover` | `write.autosave` and `write.project` (M-15) | Trust class Agent or Human, with both grants. No default profile holds `write.project`, so no default agent session lists the tool. The `user` actor holds both as Human base rights. The CLI has no `autosave recover` form (cli.md §4.5): it recovers with `project open`, and `autosave_probe`, which fills the recovery list, is Host trust only |
| `document_activate` | `write.document` (M-1) | Generated from `cmd:document.activate` (PER persistence/commands-document-activate-revert.md). Trust class Agent or Human with the grant. It sets `SessionState.active_document` only, with no revision; `err:document.not_open` and `err:document.not_found` are PER's |
| `document_revert` | `write.document` (M-1); the `destructive` registry flag and the `confirmed` rule M-14 apply | Generated from `cmd:document.revert`. PER's Surfaces text also names `HistoryRewrite`, whereas SEC's REWRITE rule (capabilities.md §4.2) covers four namespaces and not `document`; MCP computes the capabilities from SEC's table (M-1) and raises the difference to SEC and PER (DEF-SEC-R9-540). An agent call with `confirmed = true` is refused at decode step 4 (M-14) unless the session holds `destructive.confirm` from `trusted`; with `confirmed` false or absent by the command itself with `err:store.confirmation_required` and no state change; and, when the registry flag `destructive` is true and `mcp.allow_destructive` is false, at step 8 (§3.2) |
| `autosave_recoverable` (query) | `read.autosave` (M-9) | Trust class Agent or Human with the grant. Reads the session's recovery list only (PER §4.2), so it needs no write capability |

### REQ-MCP-047 — Every generated tool has the capabilities its rule gives
- **Statement:** For every `cmd:` and `qry:` identifier of the registry, the `required` list of its tool descriptor equals the result of the rules of §2.1, and no generated tool has an empty `required` list. A rule that yields no capability is a registry lint error.
- **Priority:** must

#### AC-MCP-047.1 — Descriptor equals rule
- **Criterion:** For the full registry at build time, the `required` list of every descriptor equals the rule result of §2.1 computed independently from the identifier, and the count of descriptors with an empty list is zero. Zero deviations.
- **Verification:** static-analysis (TEST-MCP-059)
- **Class:** exact

```formal
statement := all(D, mcp.tool_descriptor,
        holds(mcp.required(D) == mcp.rule_required(mcp.identifier(D)) and mcp.required(D) \== [])).
evidence := static("the rules of section 2.1").
```

#### AC-MCP-047.2 — Lint for missing mapping
- **Criterion:** A registry fixture containing one command in a namespace not listed anywhere and with no default rule fails the build with lint MCP-LINT-008; the fixture with the default rule present passes. Exact over 2 fixtures.
- **Verification:** unit (TEST-MCP-054)
- **Class:** exact

```formal
statement := holds(array.any(mcp.lint(mcp.fixture("unlisted_namespace_no_default_rule")), X => X == "MCP-LINT-008")
    and array.len(mcp.lint(mcp.fixture("unlisted_namespace_with_default_rule"))) == 0).
evidence := concrete.
```

#### AC-MCP-047.3 — Document tools and the agent refusal of revert
- **Criterion:** The registry descriptors `document_activate` and `document_revert` exist with `required` equal to `write.document`. For 100 calls of `document_revert` by an `author`-profile session on a dirty document, 100 with `confirmed = true` return `err:permission.denied` with no details and the document hash is unchanged, and 100 with `confirmed` absent return `err:store.confirmation_required` with the hash unchanged. For 100 calls of `document_activate` of an open document the result is `applied` true with `revision_after` null, and for 100 calls of a closed document `err:document.not_open`. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-065)
- **Class:** exact

```test
kind := mcp_contract.
given := [registry_descriptors(["document_activate", "document_revert"]), author_profile_session_on_dirty_document, open_document, closed_document, calls(100)].
do := [document_revert_with_confirmed_true(100), document_revert_with_confirmed_absent(100), document_activate_on_open_document(100), document_activate_on_closed_document(100)].
expect := [descriptor_required("document_activate") == "write.document", descriptor_required("document_revert") == "write.document", revert_confirmed_denied_count == 100, revert_confirmed_details == None(), revert_confirmed_hash_unchanged_count == 100, revert_unconfirmed_result_count == 100, revert_unconfirmed_hash_unchanged_count == 100, activate_open_applied_count == 100, activate_open_revision_after == None(), activate_closed_not_open_count == 100].
```

### REQ-MCP-029 — Tools are filtered by granted capabilities
- **Statement:** `tools/list` for an agent session contains exactly the generated and generic tools whose required capabilities are all granted to that session, and a call to any other tool is refused with `-32602`, the same as an unknown tool.
- **Priority:** must

#### AC-MCP-029.1 — List equals grant closure
- **Criterion:** For 500 random grant sets, the tools listed equal the set of tools whose requirement is a subset of the grant set (computed independently from the registry), and each ungranted tool called by name returns `-32602`. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-029)
- **Class:** exact

```test
kind := mcp_contract.
given := [random_grant_sets(500), registry_tools, ungranted_tools_by_name].
do := [tools_list_for_each_grant_set(), call_each_ungranted_tool_by_name()].
expect := [listed_tools == registry_tools_whose_requirement_is_granted_by(grant_set), ungranted_call_error == -32602].
```

#### AC-MCP-029.2 — List updates on grant change
- **Criterion:** After a grant change the session receives `notifications/tools/list_changed` once, and the next `tools/list` reflects the new set. Zero violations over 100 changes.
- **Verification:** integration (TEST-MCP-029)
- **Class:** exact

```test
kind := integration.
given := [grant_changes(100)].
do := [change_grant_then_tools_list_each_change()].
expect := [tools_list_changed_notifications_per_change == 1, next_tools_list_reflects_new_set == true].
```

## 3. Grant policy and profiles

### 3.1 Installation of the grants of an agent session

`agent_open` computes `granted` as the capabilities of the connection's profile at the session scope (agent-sessions.md §4; SEC G8b, G9). The `agent.open` transition
writes the `granted` set into `session.permissions` as the grants of the new session actor, with
`GrantSource::Profile { profile, granted_by = bootstrap actor }`, in the same transition that creates the session.
SEC's `permission.grant` cannot be used for this, because the bootstrap actor does not hold `write.permission`.
Rulings R7.2 accept that `agent.open` installs the session's grants in its own transition under SEC rules G8, G8b and G9
(CI-MCP-09 is closed by that ruling). A failed `agent.open` installs no grant (its transaction is refused whole).

| Capability kind | Installed scope | Reason |
|---|---|---|
| `write.ns` for a document namespace (commands with a document target) | `Branch { project, document, branch = session branch }` | Writes reach only the session branch (REQ-SEC-003, REQ-MCP-027) |
| `read.ns`, `branch.promote`, `export.unaccepted`, `write.export`, `write.sim`, `read.sim` and other targetless or project-wide rights | `Document { project, document }` of the session document | Promotion targets `base_branch`, which is another branch of the same document |
| `write.branch`, only for `cmd:branch.fast_forward` (rule M-3) | `Branch { project, document, branch = base_branch }` | The destination of promotion is `base_branch`, the only target `promote` accepts (agent-sessions.md §7.2). The grant is the session's and is revoked with it |

The `author` profile contains `write.agent` (SEC §9). With it an agent may call `agent_close` for its own session.
No agent opens a session: `agent_open` is callable only by the bootstrap actor, and with an agent session presented it is refused
(REQ-MCP-042, ADR-0809, ADR-0814). The core enforces the same rule: an `Agent` that issues `cmd:agent.open` is refused with `err:permission.denied` (SEC rule G2(d)), so the session's grants come only from the validated policy profile.

### 3.2 Profiles

The profiles are SEC policy data (security/capabilities.md §9). MCP uses them unchanged:

| Profile | Capabilities (SEC §9) | Use in this area |
|---|---|---|
| `author` (default) | As SEC §9: `read.ns` for every namespace except `permission`, and `write.ns` for every namespace except `project`, `export`, `permission`, `app` and `diag`. It excludes `history.rewrite`, `branch.promote`, `export.unaccepted` and every `host.*` | Default for agent sessions. Includes `write.agent`, which MCP narrows (§3.1) |
| `reviewer` | As SEC §9: `read.ns` for every namespace except `permission`; no `Write`, `history.rewrite`, `branch.promote`, `export.unaccepted` or `read.permission` | Read-only agents; cannot render (no `write.render`) |
| `exporter` | As SEC §9: `author` plus `write.export` | Export without unaccepted content; `export.unaccepted` is needed for `include_unaccepted` (§3.3) |
| `trusted` | As SEC §9 (ADR-1168): `author` plus `destructive.confirm` and `history.rewrite` | Opt-in only, never a default. A Host or Human actor grants it per session (`permission_apply_profile`, or the connection policy entry of §3.4). It lets the session set `confirmed` (M-14) and revert a document; §3.2's `mcp.allow_destructive` still applies to destructive tools |

Destructive commands in the `author` profile: SEC's `author` profile does not name individual commands, so a
command such as `asset.delete` is allowed by `write.asset`. MCP therefore adds a host policy, not a SEC
capability: `mcp.allow_destructive`. Its store (`host-config.json`), key, default, validation cases and safe value are defined once by platforms/native-host.md
section 10.2 (`mcp.allow_destructive`, default `false`, read by the section 5.4 read rule, safe value `false` with one
`Effect::Log` record naming the reason) and are not restated here. The load moments are MCP's requirement on the adapter:
the value is read at process start and at each accepted MCP connection (the same moments as §3.4). Section 10.2 does not yet
state them; DEF-PLAT-R11-861 asks PLAT to add them there. The adapter
hands the boolean to the MCP layer as data in the start-up input of the connection; a session in progress keeps the value it
started with. The key is host-wide, and no tool, command or effect writes the file, so no agent can set it. A browser-hosted MCP
bridge has no host process of its own; the `eidovra-host` process that holds the pairing applies the same section (hosting.md
section 4). When it is `false`, a call to
a tool whose registry `destructive` flag is true (tool-generation.md §7) is refused at decode step 8
(tool-generation.md §5) with `err:permission.denied` and `reason = "destructive_not_allowed"`. The refusal carries no
other detail: it names neither the capability nor the target (SEC ADR-1018, rulings R2.3). Setting the key to `true` is a human edit of the host configuration. The key lifts only the tool-level refusal. An agent can
confirm a command only with the `trusted` profile (M-14, ADR-1168), so a destructive command that its owner marks as requiring `confirmed` stays refused for every other agent session.

### 3.3 Consent

MCP never prompts a human. A granted capability is the consent (protocol.md §12). Two grants need a human action:

- `export.unaccepted` is granted only by a manual grant (`permission.grant`, source `Manual`) issued by a `Human`
  actor (SEC §5.2 G1, §9). The exporter profile does not contain it. The outcome path is:
  1. An agent or the bridge asks for unaccepted content (`include_unaccepted = true`); the call is refused with
     `err:permission.denied` and nothing is compiled (generic-tools.md §12).
  2. The native app shows its confirmation dialog to the user (UI owns the dialog, with the agent session and the
     document named). Its confirm control is the only source of the grant.
  3. On confirm the app issues `permission.grant` as the `user` actor (`Human`), with source `Manual`, for
     `export.unaccepted` at `Document { project, document }` of the session document, the same scope as §3.1 gives to
     `export.unaccepted`. On cancel or dismissal nothing is granted.
  4. The grant is revoked with `permission.revoke` by the user or by the host; no MCP tool grants or revokes it.
- `mcp.allow_destructive` (§3.2) is a human edit of `host-config.json` (platforms/native-host.md section 10.2).

Version 1 has no interactive consent prompt for MCP tool calls; the one confirmation above is the native app's
dialog for a Human grant, not a prompt inside MCP. The outcome path is specified by REQ-MCP-050.

### REQ-MCP-050 — Unaccepted export needs a human grant from the native app
- **Statement:** A grant of `export.unaccepted` to an agent session exists only when the `user` actor issued a `Manual` grant after the native app's confirmation, and no agent or bridge call creates it.
- **Priority:** must

#### AC-MCP-050.1 — Confirmation outcome path
- **Criterion:** For 100 `export` calls with `include_unaccepted = true` by a session without `export.unaccepted`, each is refused with `err:permission.denied` and nothing is compiled. In 100 trials the native app's confirm control issues the `user` manual grant and the next such call proceeds; in 100 trials the dialog is dismissed and the call stays refused. In 300 of 300 trials that have no `user` manual grant, the session's grants contain no `export.unaccepted`. Zero violations.
- **Verification:** ui-interaction (TEST-MCP-060)
- **Class:** exact

```test
kind := ui_interaction.
given := [session_without_export_unaccepted, export_calls(100, include_unaccepted(true)), trials(100, confirm), trials(100, dismiss), trials(300, without_user_manual_grant)].
do := [export_call_include_unaccepted(), click(native_app_confirm_control), click(native_app_dismiss_control)].
expect := [export_refused_permission_denied_count == 100, nothing_compiled == true, confirmed_then_next_call_proceeds_count == 100, dismissed_call_stays_refused_count == 100, grants_without_export_unaccepted_count == 300].
```

### REQ-MCP-048 — Destructive tools are refused by default
- **Statement:** With `mcp.allow_destructive = false`, every tool whose registry `destructive` flag is true is refused with `err:permission.denied` before its command is built, even when its SEC capability is granted, and no state changes.
- **Priority:** must

#### AC-MCP-048.1 — Every destructive tool refused under the default profile
- **Criterion:** For every destructive tool in the registry, a call with the `author` profile fully granted returns `err:permission.denied` with `reason = "destructive_not_allowed"` in 100 of 100 calls, and the document hash is unchanged, for each of six `host-config.json` states: no file, no key, the key set to `false`, the key set to the string `"true"`, the key set to `null`, and a file that is invalid JSON. With the file holding the JSON literal `true` at the start of a connection (and again for a connection accepted after a human edit that changes `false` to `true`; a session already open keeps its value) the same call proceeds to the command's own result. Zero violations.
- **Verification:** mcp-contract (TEST-MCP-053)
- **Class:** exact

```test
kind := mcp_contract.
given := [every_destructive_tool_in_registry, author_profile_fully_granted, host_config_states([no_file, no_key, key_false, key_string_true, key_null, invalid_json]), calls(100)].
do := [call_each_destructive_tool_per_state(), start_connection_with_key_true(), human_edit_false_to_true_then_new_connection(), open_session_then_edit_key()].
expect := [per_state_destructive_refused_count == 100, per_state_reason == "destructive_not_allowed", per_state_document_hash_unchanged == true, key_true_at_connection_start_proceeds == true, key_true_after_human_edit_new_connection_proceeds == true, open_session_keeps_started_value == true].
```

#### AC-MCP-048.2 — Agent confirmation refused without the trusted profile
- **Criterion:** For 100 command calls from an `author`-profile session, and 100 from a session granted `destructive.confirm` by a source other than `trusted`, each with `confirmed = true` in the arguments, every call returns `err:permission.denied` with no details at decode step 4, and the document hash is unchanged. The same calls with `confirmed` absent are decided by the command's own rules. Zero violations.
- **Verification:** mcp-contract (TEST-MCP-063)
- **Class:** exact

```test
kind := mcp_contract.
given := [calls(100, author_profile_session), calls(100, session_granted_destructive_confirm_by_source_other_than_trusted)].
do := [command_calls_with_confirmed_true(), command_calls_with_confirmed_absent()].
expect := [confirmed_true_denied_count == 200, confirmed_true_denied_details == None(), confirmed_true_denied_at_decode_step == 4, document_hash_unchanged == true, confirmed_absent_decided_by_command_rules == true].
```

#### AC-MCP-048.4 — The saved connection entry cannot name `trusted`
- **Criterion:** For each of the 2 transports (stdio, Streamable HTTP), a `host-config.json` whose `mcp.agent_profile` is `"trusted"`, otherwise valid: `agent_open` is refused with `err:permission.denied` in 2 of 2 cases, no agent session, branch or grant is created, and exactly one `Effect::Log` record with the reason `mcp.agent_profile.trusted_not_allowed` is written. The same configuration with `"author"` opens a session (2 of 2), and a `Host` or `Human` `permission.apply_profile` of `trusted` on that session then applies it (G12).
- **Verification:** mcp-contract (TEST-MCP-067)
- **Class:** exact

```test
kind := mcp_contract.
given := [host_config_with_agent_profile_trusted(stdio), host_config_with_agent_profile_trusted(streamable_http), host_config_with_agent_profile_author(stdio), host_config_with_agent_profile_author(streamable_http)].
do := [agent_open_with_trusted_on_each_transport(), agent_open_with_author_on_each_transport(), permission_apply_profile_trusted_by_host_or_human()].
expect := [trusted_open_refused_count == 2, no_session_branch_or_grant_created == true, trusted_refusal_log_reason == "mcp.agent_profile.trusted_not_allowed", trusted_refusal_log_records_per_case == 1, author_open_count == 2, apply_profile_trusted_applied == true].
```

#### AC-MCP-048.3 — Trusted session confirmation passes decode and is audited
- **Criterion:** For 100 command calls from a session of the `trusted` profile holding `destructive.confirm`, with `confirmed = true` and `mcp.allow_destructive` set to `true` at connection start, each passes decode step 4 and is decided by the command's own rules: accepted and executed in 100 of 100 cases. Each accepted call's audit entry is `Applied`, and the security audit chain holds one `TrustedCall` record for it with the session, the actor, the command and `trusted`. With `mcp.allow_destructive` `false`, the same calls return `err:permission.denied` with `reason = "destructive_not_allowed"` (REQ-MCP-048) in 100 of 100 cases.
- **Verification:** mcp-contract (TEST-MCP-066)
- **Class:** exact

```test
kind := mcp_contract.
given := [calls(100, trusted_session_holding_destructive_confirm), connection_with_allow_destructive_true_at_start].
do := [command_calls_with_confirmed_true(), set_allow_destructive_false_then_same_calls()].
expect := [decode_step_4_passed_count == 100, accepted_and_executed_count == 100, audit_entries_applied_count == 100, trusted_call_audit_records_count == 100, destructive_not_allowed_when_false_count == 100].
```

### REQ-MCP-049 — Secret material never appears in logs, audit or errors
- **Statement:** Session tokens, pairing tokens and their digests never appear in an audit entry, a diagnostic record, a tool result, an error payload or a discovery file other than the bearer token the discovery file is defined to hold (security.md §4.1).
- **Priority:** must

#### AC-MCP-049.1 — Secret scan of every output channel
- **Criterion:** For 500 calls that fail at each decode step and for 100 `agent_open` calls, a scan of the audit ring, the diagnostics log, every tool result and every error payload finds no substring equal to a token or to its digest in the same request. Zero matches.
- **Verification:** unit (TEST-MCP-051)
- **Class:** exact

```formal
statement := all(R, mcp.failing_call,
        holds(mcp.secret_match_count(R) == 0))
    & all(R, mcp.agent_open_call,
        holds(mcp.secret_match_count(R) == 0)).
evidence := [sampled(gen.FailingCall, 500), sampled(gen.AgentOpenCall, 100)].
```

### 3.4 Connection policy entry

`agent_open` takes its host-filled `profile` and `scope` (agent-sessions.md §2.3, tool-generation.md §3.3) from the
connection policy entry. The entry is the set of MCP keys in the host configuration file `host-config.json`
(platforms/native-host.md §10.2). PLAT validates the file envelope; MCP validates the two keys below, and no other area
reads them. The entry is host-wide: version 1 has no per-connection entries.

| Key | Type | When absent | Copied to |
|---|---|---|---|
| `mcp.agent_profile` | JSON string of the `ProfileName` syntax (`[a-z][a-z0-9_-]{0,31}`, security/capabilities.md §2) | `"author"` (the default profile of agent sessions, §3.2) | `AgentOpenPayload.profile`. It must be a key of `GrantPolicy`, else `err:permission.invalid_name`. It may not be `"trusted"`: that value is refused by name (`mcp.agent_profile.trusted_not_allowed`, ADR-1168 item 3) |
| `mcp.agent_scope` | JSON object of one `ScopeArg` variant (security/permission-commands.md §1) | `{"Document": {"project": <project>, "document": <document>}}` of the document named in the `agent_open` arguments | `AgentOpenPayload.scope`. `Host` is refused by rule G9 (`err:permission.invalid_scope`) |

- **Sources and moments.** For stdio, the process of the connection reads the file at its start; a stdio connection is one
  process and one session (agent-sessions.md §2.4). For Streamable HTTP, the host reads the file at process start and at
  each accepted connection, with the moments of `mcp.allow_destructive` (§3.2); a session already open keeps the values it
  started with. For a browser-hosted project, the `eidovra-host` process that holds the pairing reads it (hosting.md §4).
- **Absence.** A missing file, or a missing key, takes the default of the table.
- **Invalid entry.** A file that fails the envelope checks of platforms/native-host.md §10.2 (unreadable, too large, invalid
  JSON, duplicate key), and a key whose value has the wrong JSON type or syntax, is not used. `agent_open` is then refused
  as the table states (`err:permission.invalid_name` for the profile, `err:app.invalid_payload` for the scope), changes
  nothing, and the host writes one `Effect::Log` record with the reason. Default values are not substituted for an invalid
  entry, because the default would silently grant a different profile than the one the user wrote.
- **The `trusted` profile is per session only** (ADR-1168 item 3). An `mcp.agent_profile` of `"trusted"` is an invalid
  entry refused by name: `agent_open` is refused with `err:permission.denied`, changes nothing, and the `Effect::Log` record
  has the reason `mcp.agent_profile.trusted_not_allowed`. A session gets `trusted` only from a `Host` or `Human` act on that
  session (`permission.apply_profile`, security/grants.md G12).

## 4. Connection authentication

| Transport | Authentication |
|---|---|
| stdio | The child process inherits the trust of its launcher (the operating system user). No token; after `agent_open` the connection is bound to its own session (agent-sessions.md §2.4) |
| Streamable HTTP on `127.0.0.1` or `::1` | Bearer token: `Authorization: Bearer <token>` on every request (§4.2) |
| Browser pairing WebSocket | Pairing token (hosting.md §4.3) |

### 4.1 Discovery file

The host writes its endpoint and bearer token to a discovery file in the user's private data directory (PLAT path).
On Windows the access control list grants only the current user; on POSIX the mode is `0600`. The host creates the
file after its listener is bound, rotates the bearer token and rewrites the file at each start, and deletes the file on
clean shutdown (§2.3 of hosting.md). A file left by a crashed host is stale: its token is not accepted by the next
host, which holds a new token.

### 4.2 Token formats and hashes

| Token | Format | Stored form | Hash input |
|---|---|---|---|
| HTTP bearer (Discovery kind, actor `bootstrap`) | `mct_` plus 52 Crockford base32 characters of 32 random bytes (`^mct_[0-9A-HJKMNP-TV-Z]{52}$`) | SEC `TokenRecord`, keyed by its digest | The 32 raw bytes, decoded from the Crockford text, under the context `eidovra.token.v1` |
| Agent session (Agent kind, actor = the session's ActorId) | `ags_` plus 52 characters (agent-sessions.md §2.2) | SEC `TokenRecord`, keyed by its digest | The 32 raw bytes under `eidovra.token.v1` |
| Pairing | `ppt_` plus 52 characters (hosting.md §4.3) | SEC `TokenRecord`, keyed by its digest | The 32 raw bytes under `eidovra.token.v1` |

"Hash under context C" means the BLAKE3 derive-key mode (`blake3::Hasher::new_derive_key(C)`, then `update` with the
input bytes, then `finalize` to 32 bytes), the form used by contracts §12 and §6.1. The text form of a token is never
hashed. The comparison of a presented token's digest with the stored digest is a constant-time equality of 32-byte
values. Agent session lookup is by map key of the digest, which needs no comparison of raw tokens (agent-sessions.md §2.2).

Every token kind uses the one derive-key context `eidovra.token.v1` (host-hardening.md T2; contracts §17 rule 2). The
reference vector is named `<V-TOKEN-DIGEST>` (rulings R13.1): its input is the 32 raw bytes `00 01 02 ... 1f`, its context is
`eidovra.token.v1`, and its value is the 32-byte digest in lowercase hexadecimal that `blake3::Hasher::new_derive_key` yields
for them. The vector is the one line of the file `vectors/token-digest.tsv` (verification/test-data.md §1), generated by the
command `conformance vectors token-digest`; it is frozen as part of the completion gate of the work package that implements
the host token hash. TEST-MCP-031 substitutes `<V-TOKEN-DIGEST>` from that file and fails when the file is absent or its line
differs from the digest the host computes. The value is not written in this document, because only the reference BLAKE3
implementation can compute it. The byte input (the 32 raw bytes, never the text), the context (`eidovra.token.v1` for the
bearer, agent and pairing tokens alike) and the comparison (constant-time equality of the 32-byte digests) are fixed above, so
two implementers compute the same value.

### 4.3 Standards position

The MCP authorization specification (revision 2025-11-25) is optional. This server implements its stdio rule (the
launcher is the trust anchor, §4). It does not implement the OAuth flow: the HTTP endpoint is loopback-only and its token is
a static local credential delivered by the discovery file (§4.1), so it is not a remote protected resource. A remote or
multi-user deployment requires a superseding ADR that adds the OAuth resource-server behaviour (ADR-0812 consequence). For the hosted service that ADR is ADR-1609 (`service/hosted-mcp.md`); this section continues to govern the loopback host.

The connection gates are REQ-MCP-031 (HTTP) and REQ-MCP-032 (pairing); the stdio rule is §4.4.

### 4.4 Stdio launched from a terminal

`eidovra-headless mcp --stdio` run with stdin attached to a terminal starts normally. It writes one notice to
stderr, `eidovra-headless: stdio MCP is reading from a terminal; send JSON-RPC lines`, and continues to serve. It
never exits because of the terminal, and at end of input it exits with code 0 (cli.md §3, row 0). It does not
refuse. Scripts and interactive tests therefore behave the same way.

## 5. Filesystem restrictions

| Rule | Statement |
|---|---|
| F-1 | MCP never reads or writes a path given by the client except inside the export directory of the open project, chosen by the host configuration (`export.directory`, default `<project>/exports`). |
| F-2 | A relative path from a client is an **export-relative** path, resolved under the export directory. Absolute paths, `..` segments, drive prefixes (`C:`), UNC paths (`\\`), device names (`CON`, `NUL`, `COM1`, ...), alternate data stream syntax (`:`) and any path longer than 240 UTF-8 bytes are refused with `err:permission.path_refused` (SEC, details `rule`) before any filesystem call. A path argument that is not a string is still `err:agent.invalid_arguments` (argument shape). |
| F-3 | After resolution the canonical path must lie under the canonical export directory. A violation is `err:permission.path_refused` (SEC, rule `F-SEC-08` of filesystem-scope.md). |
| F-4 | Symbolic links, junctions and other reparse points are never followed for a created file (creation procedure below). |
| F-5 | Browser hosts have no path access. Export output is delivered as `file` frames (hosting.md §4.5) and written by the host under the export directory with F-2 to F-4. |

**Creation procedure (F-3, F-4), with the race case:**

1. Windows: open the export directory with `CreateFileW` using `FILE_FLAG_BACKUP_SEMANTICS` and `FILE_FLAG_OPEN_REPARSE_POINT`; for every component of the relative path, query its attributes with `GetFileAttributesExW` and refuse any component with `FILE_ATTRIBUTE_REPARSE_POINT`. Create the final file with `CreateFileW` and `CREATE_NEW` (no overwrite). Then call `GetFinalPathNameByHandleW` on the new handle and require the result to start with the canonical export directory. On any failure delete the file just created (it is the host's own file, so HL-4 of headless.md is not violated).
2. POSIX: open each component with `openat` using `O_NOFOLLOW | O_DIRECTORY`, create the final file with `openat(..., O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW)`, and verify with `fstat` that the file is a regular file owned by the process.
3. Both: the write goes to the created handle only. A later replacement of a path component by a link cannot redirect the write, because the parent directory is held open.

### REQ-MCP-030 — Export paths cannot escape the export directory
- **Statement:** Every file path produced or accepted by MCP passes F-2 to F-4, and a violating path changes nothing on disk, not even a temporary file.
- **Priority:** must

#### AC-MCP-030.1 — Adversarial paths refused
- **Criterion:** For a corpus of 2000 adversarial paths (traversal, absolute, drive, UNC, device names, ADS syntax, mixed separators, Unicode normalization variants, names longer than 240 bytes) and symlink and junction fixtures, zero paths resolve outside the export directory and zero files are created outside it. Zero violations.
- **Verification:** fuzz (TEST-MCP-030)
- **Class:** exact

```formal
statement := all(P, mcp.adversarial_path,
        all(K, mcp.link_kind,
            holds(mcp.resolves_outside_export(P, K) == false and mcp.file_created_outside_export(P, K) == false))).
evidence := sampled(gen.AdversarialPath, 2000).
```

#### AC-MCP-030.2 — Race between check and create
- **Criterion:** In 500 trials a fixture thread replaces the final path component with a symbolic link (or junction) to a directory outside the export directory during the create, at a random point of the procedure above. In every trial no file appears outside the export directory and the call returns either a written file inside it or `err:permission.path_refused`. Zero escapes.
- **Verification:** integration (TEST-MCP-062)
- **Class:** exact

```test
kind := integration.
given := [trials(500), fixture_thread_replaces_final_path_component_with_link_outside_export, random_point_of_creation_procedure].
do := [run_export_create_procedure_with_race()].
expect := [files_created_outside_export == 0, result == Err("permission.path_refused") or result_written_inside_export == true].
```

## 6. Threat model

| # | Threat | Mitigation | Requirement |
|---|---|---|---|
| T1 | DNS rebinding: a web page reaches the local HTTP endpoint | `Origin` validated on every request (403 when present and not allowlisted); bind to loopback only; bearer token | REQ-MCP-031 |
| T2 | A web page drives the pairing WebSocket of the native host | Pairing token; origin allowlist checked at upgrade and at `pair` | REQ-MCP-032 |
| T3 | Prompt injection makes an agent do destructive work | Destructive tools refused by default (§3.2, REQ-MCP-048); `author` has no `branch.promote` or `export.unaccepted`; dry run; audit | REQ-MCP-048, REQ-MCP-029, REQ-MCP-025 |
| T4 | Token theft from logs or the project file | Tokens stored as digests (§4.2); never in payloads, audit, diagnostics; discovery file private | INV-MCP-001 |
| T5 | Path traversal on export | F-1 to F-5 | REQ-MCP-030 |
| T6 | Resource exhaustion by a client | Limits of protocol.md §11; 4 MiB inbound messages; 64 sessions; 8 calls in flight | REQ-MCP-037 |
| T7 | Confused deputy: an agent uses a host-only command | Host-only commands are hidden and answered with `-32602` | tool-generation.md §8 |
| T8 | Replay of an old command id | Per-actor CommandId rule (agent-sessions.md §5.4, REQ-MCP-040) and the ARCH replay guard | REQ-MCP-040 |
| T9 | A second process on the same host connects | Bearer token required; stdio only from its launcher | §4 |
| T10 | Malicious project content (synthesis scripts, generator definitions) | Out of MCP scope; SYN and DATA validation with fuel and limits | SYN, DATA |
| T11 | An agent opens sessions to multiply its grants | Child sessions refused (REQ-MCP-042, ADR-0809) | REQ-MCP-042 |

### REQ-MCP-031 — HTTP endpoint refuses foreign origins and missing tokens
- **Statement:** The Streamable HTTP endpoint checks the `Origin` header first (403 when it is present and not allowlisted), then the bearer token (401 when it is missing or does not match), and binds only to a loopback address (a configuration naming any other address is refused with `err:permission.bind_refused`, SEC). A request that fails both checks gets 403.
- **Priority:** must

#### AC-MCP-031.1 — Origin, then token
- **Criterion:** Over 1000 generated requests with varied `Origin` values (absent, allowlisted, not allowlisted, `null`, mixed case, trailing dot) and token states (valid, missing, wrong, from a previous host start), the response code is 403 when the origin is present and not allowlisted, otherwise 401 when the token is not valid, otherwise the normal response. The combined case (foreign origin and missing token) is 403. Zero deviations.
- **Verification:** mcp-contract (TEST-MCP-031)
- **Class:** exact

```test
kind := mcp_contract.
given := [generated_requests(1000, origins([absent, allowlisted, not_allowlisted, null, mixed_case, trailing_dot]), tokens([valid, missing, wrong, from_previous_host_start]))].
do := [send_each_request()].
expect := [response_403_when_origin_present_and_not_allowlisted == true, response_401_when_token_not_valid == true, normal_response_otherwise == true, foreign_origin_and_missing_token_status == 403].
```

#### AC-MCP-031.2 — Loopback only
- **Criterion:** The listener's bound address is `127.0.0.1` or `::1`; a configuration naming `0.0.0.0` or any non-loopback address is refused at start with `err:permission.bind_refused` (details `address_class`, host-hardening.md B2) and the process exits with code 6 (refusal, cli.md §3). Zero exceptions over 20 configurations.
- **Verification:** unit (TEST-MCP-055)
- **Class:** exact

```formal
statement := all(A, mcp.bind_config,
        (holds(address(A) == "127.0.0.1" or address(A) == "::1") => holds(mcp.listener_bound_address(A) == address(A)))
        & (holds(address(A) == "0.0.0.0" or mcp.is_non_loopback(address(A)))
            => holds(mcp.start_result(A) == Err("permission.bind_refused") and mcp.exit_code(A) == 6))).
evidence := sampled(gen.BindConfig, 20).
```

### REQ-MCP-032 — Browser pairing accepts only the paired origin and token
- **Statement:** The pairing WebSocket accepts a connection only after a `pair` frame whose token matches an unused, unexpired pairing token and whose origin is on the allowlist, and the handshake `Origin` header is checked against the same allowlist before the upgrade.
- **Priority:** must

#### AC-MCP-032.1 — Pairing gate by failure class
- **Criterion:** Over 500 attempts (valid token and origin; wrong token; valid token and unlisted origin; no `pair` frame; reused token; expired token), the outcome is exactly one of: for an unlisted handshake origin, HTTP 403 and no upgrade; for every other invalid attempt, an upgrade followed by a `refused` frame with the matching reason and close code 4403; for valid attempts, a `paired` frame. No command is relayed in any refused attempt. Zero violations.
- **Verification:** integration (TEST-MCP-032)
- **Class:** exact

```test
kind := integration.
given := [attempts(500, kinds([valid_token_and_origin, wrong_token, valid_token_and_unlisted_origin, no_pair_frame, reused_token, expired_token]))].
do := [submit_each_attempt()].
expect := [each_outcome_in_one_of_three_classes == true, unlisted_handshake_origin_http_403_no_upgrade == true, other_invalid_upgraded_then_refused_with_matching_reason == true, refused_close_code == 4403, valid_attempts_paired == true, commands_relayed_in_refused_attempts == 0].
```

## 7. Audit and disclosure

Every agent call is audited in the host-owned audit log (agent-sessions.md §6). Diagnostics returned to a session are
filtered to records whose `source` the session may read (`read.diag`). Error messages never contain file system paths
outside the project (commands.md E2); an MCP error for a refused path says `path refused` and names the field.

## 8. Platform and browser sandbox

- Browser sandbox: the browser page is a WebAssembly application with no socket, process or file access outside OPFS.
  It cannot listen, cannot spawn, and cannot be an MCP server. Its MCP access is the bridge over the paired WebSocket
  (hosting.md §4).
- Process spawning: the native host never spawns processes for MCP. The headless binary spawns no children except
  the stdio launcher case, where the launcher is the parent.
- Filesystem: §5.
- Network: loopback only. The core has no outbound network (contracts §2 rule 5). Tools with `openWorldHint` true
  (tool-generation.md §7) only write files under the export directory.

## 9. Testing

TEST-MCP-029 to TEST-MCP-032 and TEST-MCP-042, 048 to 054, 055, 059, 062 and 063 in [tests.md](tests.md).
