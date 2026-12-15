# MCP operations

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-445 to REQ-UI-449. The MCP host, pairing and sessions are
MCP's (`mcp/`, ADR-0801 to ADR-0805); this panel is `ui:panel.mcp_operations`, whose content `mcp/hosting.md` §8 assigns to it:
connected agent sessions, the paired browser origin, and the pairing token state (issued, used, expired).

## ui:panel.mcp_operations — MCP operations

Shows the MCP host's state: the endpoint and its listening state, connected agent sessions with their grants, the
paired browser origin (browser builds that run through the host), the pairing token state, and the recent tool calls
from the audit log. Grants are read here and changed elsewhere: `cmd:permission.grant` declares `UI: none` and states that
grants are read-only in this panel (`security/permission-commands.md`), so this panel sends no grant, revoke, profile or
policy command. Sessions are closed here.

### Layout (px)

```
+-- MCP ------------------------------------------ endpoint 127.0.0.1:8765 · listening ----+ 24
| Pairing     origin https://… (paired)   token: used                                        | 24
| v Agent sessions (2)                                                                       | 20
|   agent-7f3a…  branch agent/a-7f-3a1c   grants: read.*, write.layer, write.node   [grants]| 20
|   agent-b201…  branch agent/b2-01f0     grants: read.*                          [grants]| 20
| v Recent calls (audit)                                                                     | 20
|   10:42:11  agent-7f  layer_create  ok        10:42:09  agent-b2  node_get  ok              | 20
+--------------------------------------------------------------------------------------------+
| 2 sessions · endpoint 127.0.0.1:8765                                                        | 20
+--------------------------------------------------------------------------------------------+
```

- Rows 20 px; header and token rows 24 px; the session row is one line, with grants truncated and their full list in the
  tooltip.
- Token state is one of `none`, `issued`, `used`, `expired` (the four values of `PairingTokenStatus`), never the token itself. No countdown is shown: `PairingTokenStatus::Issued` carries a monotonic deadline that has no relation to Tick time, and the host moves the state to `expired` itself, so the next snapshot shows it.

### Window sizes

Workspace `ui:ws.mcp_activity` (`workspaces/mcp-activity.md`): the group "Left top" with the tabs `agent_sessions` and `mcp_operations`.
The panel body is the group rectangle below its 24 px tab strip. Body less the 24 px panel header, the 24 px pairing row and the
20 px footer leaves the sessions and audit area; its section headers take 40 px and rows are 20 px.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 40, 56, 340, 480 | Body 456; area 388 px after the header, pairing row and footer; less the two section headers (40 px) that is 348 px: 17 rows shared by the sessions and the audit list. Full layout. |
| 1366×768 | 40, 56, 340, 480 | As at 1920×1080: 17 rows. Full layout. |
| 1024×640 | 64, 56, 200, 560 | Not a rail: body 536; area 468 px, less the section headers: 428 px, 21 rows. At 200 wide a session row shows its branch only; the grant summary moves to its tooltip and to Grants…. |

### Data source

- `qry:agent.sessions` (sessions), `qry:agent.session` (one session's grants and branch). The recent calls are not a query of the panel (next bullets).
- `qry:permission.policy` for the policy profile and `qry:permission.actor` for an actor's effective grants.
- Boundary facts come from the `HostSnapshot` the frame function receives (`_interfaces.md` C-28, ADR-0026), and from nowhere else: `HostSnapshot.endpoint` (`Some` text is the endpoint and the state "listening"; `None` is "host not running"), and `HostSnapshot.pairing` (`PairingStatus`, SEC): `bridge` is `Unpaired` or `Paired { origin, .. }` and `token` is `None`, `Issued`, `Used` or `Expired`. It never carries a token. The panel does not read `qry:agent.bridge`.
- Recent calls are `HostSnapshot.agent_audit` (`HostRead<Vec<SessionAudit>>`, C-30, CR-6): the host-answered `qry:agent.audit` has no `QueryRequest` variant (`queries.md` §7), so the host reads it after its authorization step and the panel shows what the snapshot holds, at most `AUDIT_ROWS_PER_SESSION = 50` entries per session, merged in descending `seq` order within a session and shown by session. `Refused` shows the error state of `common.md` §2 rule 2 with `err:permission.denied` and no rows (AC-UI-304.4); `NotRunning` shows "host not running".

### Controls

| Control | Command |
|---|---|
| Grants (per session) | `local:` (opens a read-only dialog, no history entry): the dialog lists the rows of `qry:permission.actor` (one row per capability and scope). It sends no command (see the Layout note) |
| Close session | `cmd:agent.close` `{ session }` (MCP), after the confirmation of REQ-UI-448 |
| Pair browser | `cmd:agent.pair_browser` (MCP, `mcp/hosting.md` §8; `_interfaces.md` C-16). Enabled only for the user actor, when `HostSnapshot.pairing.bridge` is `Unpaired` and `HostSnapshot.endpoint` is `Some`; disabled otherwise with the reason "Host not running" (for an agent actor, the reason "Only you can pair a browser") |
| Unpair | `cmd:agent.unpair_browser` (MCP, `mcp/hosting.md` §8). Enabled only for the user actor, when `HostSnapshot.pairing.bridge` is `Paired`; disabled otherwise with the reason "Not paired" |

Revoke all, Apply profile, grant and revoke are not controls of this panel (`UI: none` in the SEC definitions). The
destructive action of this panel is Close session.

#### Approvals (DEF-UI-R1-313)

There is no approval queue in the MCP or SEC definitions, so the footer shows no approval count and the panel has no
approve or deny control. A future approval flow is a change to MCP's definitions and would add its own list here.

Destructive actions (close session) show a confirmation and name the session.

### Selection

A session row is panel-local; sessions are not domain selections.

Virtualization: the sessions list and the audit list can each exceed 200 rows. Each renders only its `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. The audit list holds at most `AUDIT_ROWS_PER_SESSION` = 50 entries per session; each list is limited to 65 536 rows (`common.md` §9.3), and a session past the limit shows "Showing the first N. Refine the search." in its section.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: host not running | "The MCP host is not running. Agents cannot connect." (`HostSnapshot.endpoint` is `None`) |
| Empty: no sessions | "No agent is connected." |
| Empty: no audit calls | "No calls yet." |
| Pairing token | The pairing line shows "token: none", "token: issued", "token: used" or "token expired · pair again" (`PairingTokenStatus`) |
| Loading | "Loading..." in the sessions area, shown after 150 ms (`common.md` §2) |
| Stale | "Out of date: this list is from the last host snapshot and refreshes with the next one." |
| Partial | "Showing 50 of M calls for this session." when the audit holds more than `AUDIT_ROWS_PER_SESSION` entries |
| Audit read refused | The Recent calls section shows the error line with `err:permission.denied`, no rows and no Retry button; the sessions list is unaffected |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Pair browser | "Host not running" (no endpoint), "Only you can pair a browser" (agent actor), or "Already paired" (bridge is `Paired`) |
| Unpair | "Not paired" |
| Grants…, Close session, Copy session id | "Select a session first." |

### Context menu

Session: Grants… (opens the read-only grants dialog), Close session, Copy session id (never the token). Audit row:
Copy call, Filter to session.

### Keyboard

Listbox model for sessions; Enter opens Grants. Tab order: Pairing action, session rows, audit filter.

Keymap context: Enter (Grants) is the only chord this panel binds, in the keymap context `Panel:ui:panel.mcp_operations` (ADR-1515); users rebind it with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. Enter is not browser-reserved, and the browser profile binds the same chord. The workspace context `Workspace:ui:ws.mcp_activity` binds none. Close session has no default chord.

### Accessibility

Session rows are `listitem`s with the branch and grant count in the name. Token state is text, never colour alone.

- The sessions list is named "Agent sessions, <N> connected"; the audit list is named "Recent calls, <N> entries".
- Selection: moving focus between session rows announces nothing; choosing a session announces "Session <actor> selected" once.
- Non-colour cues: the pairing state and token state are text; a refused audit read is the text of its error line with `err:permission.denied`; an audit outcome of `error` shows the error code as text.
- Reduced motion: the sections expand and collapse without easing; the endpoint's "listening" state is text.

### Native and browser

Native hosts MCP directly. In the browser, the panel shows the pairing state of the native host it pairs with
(ADR-0805); without a host it says so and the rest of the application works.

### REQ-UI-445 — Session list
- **Statement:** The session list shows each `qry:agent.sessions` entry with its ActorId, branch and grant summary, in the query's order.
- **Priority:** must

#### AC-UI-445.1 — Rows
- **Criterion:** For 2 sessions the panel shows 2 rows in query order with their branch names, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(session_rows(sessions_fixture(2))) == 2 and row_branches(session_rows(sessions_fixture(2))) == branch_names_in_query_order(sessions_fixture(2))).
evidence := concrete.
```

### REQ-UI-446 — One capability per grant envelope
- **Statement:** The grants dialog is read-only: it lists the capabilities of `qry:permission.actor` for the session's actor, one row each, and sends no command. Grant and revoke remain commands of SEC, used from the CLI and MCP.
- **Priority:** must

#### AC-UI-446.1 — Read-only grants dialog
- **Criterion:** Opening the grants dialog of a session with three granted capabilities shows three rows matching `qry:permission.actor`, with zero envelopes sent by any control in the dialog.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [session_with_grants(3)].
do := [open_grants_dialog(), activate_each_control_in_dialog()].
expect := [grant_rows == 3, grant_rows_match == qry:permission.actor(session_actor()), envelopes_from_dialog == 0].
```

### REQ-UI-447 — Token never displayed
- **Statement:** The panel never displays or copies the bearer token or the pairing token value, only its state.
- **Priority:** must

#### AC-UI-447.1 — No token text
- **Criterion:** Static analysis finds no panel code path that formats a token value into a string, and the rendered panel contains no string of the token length matching the token format.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(token_formatting_paths(panel_code())) == 0) & all(S, rendered_string, holds(str.byte_len(S) == token_length()) => holds((\+ token_format_matches(S)))).
evidence := [static("static search of the panel code paths for formatting of a token value into a string"), static("rendered panel strings of token length matching the token format")].
```

### REQ-UI-448 — Destructive actions confirm
- **Statement:** Close session sends `cmd:agent.close` only after a confirmation naming the session.
- **Priority:** must

#### AC-UI-448.1 — Confirmation gate
- **Criterion:** Cancel sends zero envelopes; OK sends exactly one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [session(), confirmation_dialog("session")].
do := [close_session(), choose("Cancel"), close_session(), choose("OK")].
expect := [envelopes_after_cancel == 0, envelopes_after_ok == 1].
```

### REQ-UI-449 — Audit rows
- **Statement:** The audit list shows each recent call with time, session, tool name and outcome from `HostSnapshot.agent_audit` (the host-answered `qry:agent.audit`).
- **Priority:** must

#### AC-UI-449.1 — Columns
- **Criterion:** A call record with outcome `error` shows the error code in the outcome column, with zero differences over 20 records.
- **Verification:** unit
- **Class:** exact
```formal
statement := all(R, mcp.audit_record, holds(outcome(R) == Error()) => holds(mcp.audit_outcome_cell(R) == error_code(R))).
evidence := sampled(gen.ErrorAuditRecord, 20).
```

### REQ-UI-1249 — MCP operations states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its only chord, Enter, is a binding in the keymap context `Panel:ui:panel.mcp_operations`.
- **Priority:** must

#### AC-UI-1249.1 — States, sizes and context
- **Criterion:** The states host-not-running, no-sessions, no-audit-calls and loading render the exact texts of the States table, and the pairing line reads "token: none", "token: issued", "token: used" and "token expired · pair again" for the four `PairingTokenStatus` values (string equality, 8 of 8); the group rectangles at 1920x1080 and 1366x768 are 40,56,340,480 and at 1024x640 are 64,56,200,560, at tolerance 0; the visible sessions and audit rows are 17, 17 and 21 at those sizes; Enter is bound in `Panel:ui:panel.mcp_operations`, and the browser profile binds it too.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.mcp_operations"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["host_not_running", "no_sessions", "no_audit_calls", "loading"]), render_token_states(["none", "issued", "used", "expired"]), read_group_rects(), read_list_rows(), read_keymap_context(["Enter"])].
expect := [state_texts == table_texts, token_texts == ["token: none", "token: issued", "token: used", "token expired · pair again"], group_rects == [[40, 56, 340, 480], [40, 56, 340, 480], [64, 56, 200, 560]], list_rows == [17, 17, 21], keymap_context == "Panel:ui:panel.mcp_operations", browser_enter_bound == 1].
```

### TEST-UI-1249 — MCP operations states, sizes and keymap context
- **Verifies:** AC-UI-1249.1
- **Method:** ui-interaction

### TEST-UI-445 — Session rows
- **Verifies:** AC-UI-445.1
- **Method:** unit

### TEST-UI-446 — Grant envelopes
- **Verifies:** AC-UI-446.1
- **Method:** ui-interaction

### TEST-UI-447 — No token text
- **Verifies:** AC-UI-447.1
- **Method:** static-analysis

### TEST-UI-448 — Confirmation
- **Verifies:** AC-UI-448.1
- **Method:** ui-interaction

### TEST-UI-449 — Audit columns
- **Verifies:** AC-UI-449.1
- **Method:** unit
