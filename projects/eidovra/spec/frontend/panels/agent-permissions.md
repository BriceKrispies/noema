# Agent permissions

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-802 to REQ-UI-803. The grants, the profile policy and their
commands are SEC's (`security/capabilities.md`, `cmd:permission.*`, `qry:permission.policy`, `qry:permission.actor`).
The registry row `ui:panel.agent_permissions` is in `application-shell/panel-registry.md` §1.

## Agent permissions panel (`ui:panel.agent_permissions`)

Shows the profile policy and the effective grants of each actor, and lets the user actor change them. Agent actors see
the same rows and never get the controls. The panel shows only what SEC answers; it decides no permission itself.

### Layout (px)

```
+-- Agent permissions ---------------------------------------- [policy v] --+ 24
| Actor: agent:claude-01 (session s-41)                                      | 24
| Capability            Scope              Source        [revoke]           | 20
| document.write        document fox      grant         [revoke]           | 20
| canvas.read           project           profile       (profile author)   | 20
| filesystem.export     export dir        grant         [revoke]           | 20
| [ Apply profile v ]   [ Revoke all ]                                       | 24
+----------------------------------------------------------------------------+
```

- The rows of `qry:permission.actor`, one row per capability and scope. The `Source` column reads `grant` or `profile`.

### Data source

- `qry:permission.policy` for the profile policy shown in the policy menu.
- `qry:permission.actor` for the rows of the selected actor. The actor list comes from `qry:agent.sessions`.

### Controls

| Control | Command | Enable rule |
|---|---|---|
| Revoke (per row) | `cmd:permission.revoke` (one exact grant) | the user actor only; disabled for every other actor with the reason "Only you can change grants" |
| Revoke all | `cmd:permission.revoke_all` | the user actor only |
| Apply profile | `cmd:permission.apply_profile` at a scope | the user actor only |
| Policy menu | `cmd:permission.set_policy` | the user actor only |
| Grant | `cmd:permission.grant` | the user actor only; scope picked from the document scopes |

Every change is one envelope per activation. Revoke all asks for confirmation that names the actor.

### Selection

The selected actor is panel-local focus. The grant rows are panel-local focus too; no domain selection is written.

### States

| State | Text |
|---|---|
| No actor selected | "Choose an agent session to see its grants." |
| Actor has no grants | "No grants. The agent can only read." |
| Not the user actor | The controls are shown disabled with the reason of the table |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Revoke (user actor only); Copy capability name.

### Keyboard

Listbox model for rows; Delete on a focused row starts Revoke, with the confirmation of REQ-UI-803.

### Accessibility

Each row's name reads the capability, scope and source, for example "document.write, document fox, grant".

### Native and browser

Identical.

### REQ-UI-802 — Rows from SEC
- **Statement:** The grant rows are the rows of `qry:permission.actor` for the selected actor, in the query's order, with the source of each grant.
- **Priority:** must

#### AC-UI-802.1 — Rows match the query
- **Criterion:** For an actor with three rows returned by the query, the panel shows three rows in that order with the same capability, scope and source, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, array(ui.grant_row), holds(array.len(R) == 3) => holds(ui.panel_rows(R) == R)).
evidence := universal.
```

### REQ-UI-803 — Only the user changes grants
- **Statement:** The change controls send their command only when the actor of the caller is the user; for an agent actor they are disabled and send nothing.
- **Priority:** must

#### AC-UI-803.1 — Disabled for agents
- **Criterion:** With an agent actor selected, the Revoke, Revoke all, Apply profile, Grant and policy controls are disabled, and activating each sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [agent_actor_selected()].
do := [activate(revoke_row()), activate(revoke_all()), activate(apply_profile()), activate(grant()), activate(policy_menu())].
expect := [controls_disabled == 5, envelopes_sent == 0].
```

### TEST-UI-802 — Grant rows
- **Verifies:** AC-UI-802.1
- **Method:** unit

### TEST-UI-803 — Agent controls disabled
- **Verifies:** AC-UI-803.1
- **Method:** ui-interaction
