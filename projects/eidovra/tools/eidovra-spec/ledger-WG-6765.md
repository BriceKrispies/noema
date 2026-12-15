# Ledger WG-6765: the `trusted` agent profile

Scope: `security/capabilities.md` §4.2 and §9, `security/grants.md` (G10, G12, the authorization step 2 and §2.1), `security/audit-and-secrets.md` (rules C8 and the variant `TrustedCall`), `security/permission-commands.md` (REQ-SEC-038 and REQ-SEC-040), `security/tests.md`, `mcp/security.md` (§3.2, M-14, REQ-MCP-048), `mcp/tool-generation.md` (the `confirmed` key), `mcp/agent-sessions.md` (§4, §6.1, `cmd:agent.open` step 3), `mcp/tests.md` and ADR-1168. The owner decision of 2026-12-12 is stated there. The rows below are choices the decision did not settle. Each is written in the spec as the recommendation shown, so a change is an edit of the block that states it.

## Readings taken

| # | Point | Reading written | Why |
|---|---|---|---|
| L1 | Shape of the audit record | A new `SecurityEvent` variant `TrustedCall { session, command, profile }` (variant count 14 to 15), appended to the persisted chain like every security event. Fields: `session` = the session's ActorId text, outer `actor` = the same ActorId, `command` = canonical id, `profile` = `trusted`. | The owner asked for session and actor in the audit. The chain is durable and host-written (A1 to A7). The alternative, a field on the MCP `AuditEntry`, lives in a host-memory ring that is not restored across restarts (agent-sessions §6.1, §12). |
| L2 | Which calls are audited | An accepted Execute call of an agent holding `trusted` whose required permissions include `destructive.confirm` or `history.rewrite`, or whose payload has `confirmed = true` (rule C8). Refused calls keep only `AuthorizationDenied`; dry runs record nothing. | "Destructive or history-rewriting call made under trusted" needs one test that a verifier can apply to any command from the registry. |
| L3 | Source test in G10 | An agent may confirm only when its `destructive.confirm` grant has source `GrantSource::Profile { profile = trusted }`. A manual `permission.grant` of `destructive.confirm` to an agent does not open the check. | The owner wrote "holds `DestructiveConfirm` through the `trusted` profile". Checking the source makes that exact. |
| L4 | Revocation | `permission.revoke` of `destructive.confirm` and `history.rewrite` for the session, one exact grant each (G5). No profile-wide revoke command is added. | G5 removes one exact key, and the owner asked for no new command. The next `confirmed = true` call is refused by G10 (AC-SEC-040.5). |
| L5 | Grant route through the bootstrap connection | The `mcp.agent_profile` entry of the host configuration, set by the user, is treated as the Host or Human profile choice of `agent.open`. G8b is unchanged. | The owner said "a Host or Human actor" grants it "through agent.open's profile choice", while the MCP `agent.open` comes from the `bootstrap` connection, which is neither (capabilities §3.1). Refusing the bootstrap naming `trusted` would change G8b, which the owner said to keep. |
| L6 | Interaction with `mcp.allow_destructive` | Unchanged. With the host setting `false`, destructive tools are still refused at decode step 8 (REQ-MCP-048), even for a `trusted` session. The `trusted` profile lifts only the `confirmed` refusal. | The owner's decision concerns the profile. The host setting is a separate outer gate that REQ-MCP-048 states as its own rule. |

## Questions

**Q1. Does a Human's manual `permission.grant` of `destructive.confirm` or `history.rewrite` to an agent stay allowed?**
- Option A (recommended, written): allowed, as today (G1 with G2(a)). The agent still cannot confirm without a `trusted`-sourced grant (L3), so the manual grant alone opens no confirmation.
- Option B: refuse `permission.grant` of these two capabilities to an `Agent` target, so that they can come only from `trusted`.
- The owner's sentence "only a Host or Human actor can grant it, ... through apply_profile or agent.open's profile choice" can be read as either. Option A is easy to reverse: one refusal row in G2(a).

**Q2. Is the user's `mcp.agent_profile` entry a Host or Human profile choice?** (L5)
- **Answered (owner, 2026-12-12): per session only.** The saved `mcp.agent_profile` entry may not name `trusted`; the host-config validation refuses it by name (`mcp.agent_profile.trusted_not_allowed`), and the owner grants it to a session when it opens or later. Recorded in ADR-1168 item 3, grants.md G12 and row T9, mcp/security.md §3.4, AC-MCP-048.4 and TEST-MCP-067. Q1 and Q3 stand as written.
- Option A (recommended, written): yes, the entry is set by the user in the host configuration.
- Option B: no. Then the bootstrap connection may not name `trusted` in `agent.open`, and a session gets the profile only from `permission.apply_profile`. This narrows G8b for one profile name, and the owner asked for G8b unchanged, so it is a decision for the owner.

**Q3. Which history rewrites are covered?** The rule is the `HistoryRewrite` capability of the command's required permissions (capabilities §4.2). The one command that the spec names is `cmd:document.revert`. The text does not say whether a future command with a `REWRITE_VERBS` verb is covered, but it does through §4.2, which gives it `HistoryRewrite` automatically. Written as covered. Reversible by removing `HistoryRewrite` from `trusted`.

## Not changed

- Rules G2, G8b, G9 and G11, ADR-1017 and the refusal list of the decision: `permission.grant`, `permission.apply_profile`, `permission.revoke_all`, `permission.set_policy`, `host.clock`, the clipboard, `agent.open` and `job.cancel` remain refused to every agent. Their text is untouched.
- `worked-session.md` lists no profile, so it has no change for this decision.
- The default `GrantPolicy`: `trusted` is a shipped profile, but no session holds it by default. `mcp.agent_profile` still defaults to `author`.
