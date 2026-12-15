# Agent sessions

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-800 to REQ-UI-801. Session records, grants and the open and
close commands are MCP's (`mcp/agent-sessions.md`, `cmd:agent.open`, `cmd:agent.close`, `qry:agent.sessions`,
`qry:agent.session`). The registry row `ui:panel.agent_sessions` is in `application-shell/panel-registry.md` §1.

## Agent sessions panel (`ui:panel.agent_sessions`)

Lists the agent sessions connected to the MCP host, one row each, with the actor, the branch the actor works on for the
active document and the grant summary. The panel opens and closes sessions only through the MCP commands; it never edits
a session's grants (that is `ui:panel.agent_permissions`).

### Layout (px)

```
+-- Agent sessions ------------------------------------------------- [refresh] --+ 24
| Session         Actor             Branch          Grants                       | 20
| s-41  claude    agent:claude-01   wip/legs        3 capabilities               | 20
| s-42  review    agent:review      main            1 capability                 | 20
+-----------------------------------------------------------------------------------+
| 2 sessions · host running                                                         | 20
+-----------------------------------------------------------------------------------+
```

- Rows 20 px high; the list fills the panel. The footer is 20 px.

### Data source

- `qry:agent.sessions` for the rows, in the query's order.
- `qry:agent.session` for the row shown in the detail line of the selected row.
- The host state from `HostSnapshot.endpoint` (`Some` is running, `None` is not running; `_interfaces.md` C-28, ADR-0026).

### Controls

| Control | Command |
|---|---|
| Close (per row) | `cmd:agent.close` `{ session }`, after the confirmation of REQ-UI-801 |
| Open session (footer) | `cmd:agent.open`; enabled only when the host is running |
| Refresh | Re-issues the query; sends no command |

### Selection

A session row is panel-local focus. It is not a domain selection and it is not stored in `selection.items`.

### States

| State | Text |
|---|---|
| No sessions | "No agent is connected." |
| Host not running | "The MCP host is not running. Agents cannot connect." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Show grants (opens `ui:panel.agent_permissions` at the session's actor); Close session.

### Keyboard

Listbox model. Up and Down move the row focus; Enter shows the grant summary of the focused row; Delete starts the Close
confirmation.

### Accessibility

Each row is a `listitem` whose name carries the session id, actor and grant count. The footer count is a polite live
region.

### Native and browser

Native hosts the MCP host directly. In the browser the rows come from the paired native host; without a host the panel
shows the "host not running" state and the rest of the application works.

### REQ-UI-800 — Rows from the query
- **Statement:** The panel shows each `qry:agent.sessions` entry as one row with the session id, the ActorId, the branch and the grant count, in the query's order.
- **Priority:** must

#### AC-UI-800.1 — Row order and fields
- **Criterion:** For a query result of three sessions in the order s-41, s-42, s-43, the rows appear in that order and each row shows the id, actor, branch and grant count of its entry, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, array(ui.session_entry), holds(array.len(R) == 3 and ui.session_ids(R) == ["s-41", "s-42", "s-43"]) => holds(ui.session_rows(R) == ui.entry_fields(R))).
evidence := universal.
```

### REQ-UI-801 — Close needs confirmation
- **Statement:** Close sends `cmd:agent.close` only after a confirmation that names the session; Cancel sends nothing.
- **Priority:** must

#### AC-UI-801.1 — One envelope after confirm
- **Criterion:** Close on s-41 followed by Cancel sends zero envelopes; Close followed by Confirm sends exactly one `cmd:agent.close` with `session` = s-41.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [session_row("s-41")].
do := [click(close(session("s-41"))), click(cancel), click(close(session("s-41"))), click(confirm)].
expect := [envelopes_after_cancel == 0, agent_close_envelopes_after_confirm == 1, agent_close_session == "s-41"].
```

### TEST-UI-800 — Session rows
- **Verifies:** AC-UI-800.1
- **Method:** unit

### TEST-UI-801 — Close confirmation
- **Verifies:** AC-UI-801.1
- **Method:** ui-interaction
