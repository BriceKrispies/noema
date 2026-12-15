# ui:ws.mcp_activity — MCP activity and inspection workspace

Area `UI`. Index: [index.md](index.md). Identifier blocks REQ-UI-770..779 (the first definition) and REQ-UI-1140..1144 (WG-6849 expansion). Mockups: [../mockups/mcp-activity.svg](../mockups/mcp-activity.svg) (the earlier drawing) and [../mockups/x-mcp-activity.svg](../mockups/x-mcp-activity.svg) (the same tree, with the capability and pending-transaction views). Shared rules: [shared-rules.md](shared-rules.md). Domain: `mcp/` (sessions, audit, capabilities, permissions), `architecture/derived-content.md`.

## 1. Purpose

Show what external agents are doing to the project and let a human inspect, compare and accept it. The workspace lists agent sessions, their tool calls (the audit log), the changes each agent made on its experimental branch, the permission grants in force, and the jobs and diagnostics those calls started. It is a read-mostly surface: the write actions are branch promotion, session close and permission changes, each a command. The brief's autonomous MCP scenario ends here, where an accepted agent asset is exported.

## 2. Default panel arrangement

The default tree of this workspace is `preset(mcp_activity)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `H[a=340, b=*]`, `V[a=480, b=*]`, holding the group `ui:panel.agent_sessions`, `ui:panel.mcp_operations` above the group `ui:panel.jobs`, `ui:panel.log`; the centre column `V[a=*, b=320]` holding the Document group (DOC, with `ui:panel.viewport`, the comparison viewport) above the group `ui:panel.agent_changes`; and the right dock `H[a=*, b=360]`, `V[a=500, b=*]`, holding the group `ui:panel.revision_history`, `ui:panel.properties` above the group `ui:panel.agent_permissions`, `ui:panel.diagnostics`.

Primary panel: `ui:panel.agent_sessions`. The tab strip of the sessions group reads "Agent sessions | MCP operations": the registry titles of `ui:panel.agent_sessions` and `ui:panel.mcp_operations` (`application-shell/panel-registry.md`), and the mockup's tab labels are these registry titles.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(mcp_activity)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Agent sessions and MCP operations | 48, 56, 340, 480 | 48, 56, 340, 480 | 72, 56, 200, 560 |
| Jobs and log | 48, 541, 340, 515 | 48, 541, 340, 203 | rail: 48, 56, 24, 560 |
| DOC group | 393, 56, 1162, 675 | 393, 56, 608, 363 | 277, 56, 518, 435 |
| Viewport (comparison) | 393, 80, 1162, 651 | 393, 80, 608, 339 | 277, 80, 518, 411 |
| Agent changes | 393, 736, 1162, 320 | 393, 424, 608, 320 | 277, 496, 518, 120 |
| Revision history and properties | 1560, 56, 360, 500 | 1006, 56, 360, 500 | 800, 56, 200, 560 |
| Agent permissions and diagnostics | 1560, 561, 360, 495 | 1006, 561, 360, 183 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 340 − 360 = 1162`; DOC height `995 − 320 = 675`; left groups 480 and `995 − 480 = 515`; right groups 500 and `995 − 500 = 495`.
- 1366×768: no collapse step. Centre width `1308 − 700 = 608`; DOC height `683 − 320 = 363`, so the viewport is 339 high, above the 320-point floor and no floor step applies; left groups 480 and `683 − 480 = 203`; right groups 500 and `683 − 500 = 183`. No clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `976 − 24 − 200 − 5 − 5 − 200 − 24 = 518`; DOC height `560 − 120 − 5 = 435`. Splitters: x 272 to 277, x 795 to 800, y 491 to 496. The viewport is 518 × 411, above the floor.

The tree is unchanged by WG-6849 phase B: the capability catalogue is the Capabilities view of `ui:panel.mcp_operations` (views Calls and Capabilities, one panel id), and the pending-transaction preview and the cancel control are in `ui:panel.agent_changes`; no new panel id is added.

## 3. Toolbar contents

- **Tool-options bar:** Session selector (All, or one agent session), Filter (`AgentActivityFilter`, section 6), Compare (`cmd:viewport.compare_set` with the base and the agent's branch head), Sync views toggle (`cmd:viewport.sync_set`), Promote (`cmd:branch.fast_forward`, section 7.3), Close session (`cmd:agent.close`), Revoke grants (`cmd:permission.revoke`, `cmd:permission.revoke_all`).
- **Tool strip:** Select, Pan, Zoom, Compare slider (session).
- **Status bar:** host connection state (section 7.5), session count, pending calls, last audit timestamp.

Each tool-options control that is disabled shows its reason as text next to it (REQ-UI-776, section 7.3). No control is disabled without a reason.

## 4. Task-specific panels

- **Agent sessions** (`ui:panel.agent_sessions`): one row per session with the actor id, the agent label, branch name, state (`open`, `idle`, `closed`), and the grant profile. Data: `qry:agent.sessions` and `qry:agent.session`.
- **MCP operations** (`ui:panel.mcp_operations`): the audit log of calls, newest first: time, session, tool name (`ns_verb` form, ADR-0800), arguments summary (section 7.1), dry-run flag, outcome and error code. Data: `qry:agent.audit`, in pages of 100 (section 7.1).
- **Agent changes** (`ui:panel.agent_changes`): the list of commands applied on the agent branch since its base, in order, with the affected entity ids. Data: `qry:history.list` filtered to the branch and `qry:branch.list`.
- **Permissions** (`ui:panel.agent_permissions`): the grant set of the selected session and the policy profile it came from; `qry:permission.actor`, `qry:permission.policy`.
- **Log** (`ui:panel.log`, tab label Log, bottom group): diagnostic records for the agent's calls, `qry:diag.records`.
- **Diagnostics** (`ui:panel.diagnostics`, tab label Diagnostics, right group): the query results of the selected agent session and the pen capability rows of the registry row (`application-shell/panel-registry.md` section 1). The two rows are distinct panels; this workspace shows both.

- **Capabilities** (Capabilities view of `ui:panel.mcp_operations`): the tool catalogue the host offers, grouped by namespace, from `qry:agent.capabilities` and `qry:agent.contract`: tool name, the command or query it maps to, whether it is read-only, whether it supports dry run, and the grant it requires. A tool the selected session may not call shows its missing grant as text.
- **Pending transaction preview** (the Pending section of `ui:panel.agent_changes`): when an agent session has an open transaction or a dry-run result, the list of commands it would apply and the entities each would change, from the dry-run result in `qry:agent.audit`; nothing is applied from this view, Promote and the agent's own commit are the only ways in.
- **Cancel an agent call**: a call that started a job (an export, a bake, a long query) shows Cancel on its row, which sends `cmd:job.cancel` for that job; a cancelled call is audited with outcome `cancelled`.
- **Connection state** (status bar): connected, reconnecting, disconnected; the sessions list and capability list keep their last values marked "stale" while disconnected (section 7.5).

## 5. Components

```
McpActivityWorkspace
├─ ToolOptionsBar: SessionSelect, Filter, Compare, SyncViews, Promote, CloseSession, RevokeGrants
├─ ToolStrip (select, pan, zoom, compare slider)
├─ DockArea
│  ├─ AgentSessions / McpOperations (audit table)
│  ├─ Jobs / Log
│  ├─ Viewport (base and agent revision side by side or slider)
│  ├─ AgentChanges (ordered command list)
│  ├─ RevisionHistory / Properties
│  └─ AgentPermissions / Diagnostics
└─ StatusBar
```

## 6. Types

### type:AgentActivityFilter

- **Owner:** UI

```rust
/// Filter of the activity view. Owner: UI. Session state; not persisted.
pub struct AgentActivityFilter {
    pub session: Option<ActorId>,          // None = all sessions
    pub tool_prefix: Option<SmolStr>,      // matches the namespace part of the tool name, e.g. "draw"
    pub outcome: Option<ActivityOutcome>,  // None = all
    pub dry_run: Option<bool>,
    pub since: Option<Timestamp>,          // metadata filter only (contracts §8)
}
```

### type:AgentActivityRow

- **Owner:** UI

```rust
/// One row of the MCP operations table, built from qry:agent.audit. Owner: UI.
pub struct AgentActivityRow {
    pub session: ActorId,
    pub at: Timestamp,                     // metadata
    pub tool: SmolStr,                     // ns_verb form (ADR-0800)
    pub args_summary: SmolStr,             // at most 200 characters; see section 7.1
    pub args_truncated: bool,              // true when the summary was cut to 200 characters
    pub dry_run: bool,
    pub outcome: ActivityOutcome,
}
```

### type:ActivityOutcome

- **Owner:** UI

```rust
/// Result of a row's outcome. Owner: UI.
pub enum ActivityOutcome { Applied, Refused(SmolStr), DryRun, Failed(SmolStr) }
```

`ActivityOutcome::Refused` and `Failed` carry the error code as text; the text is the `err:` code of the owner.

## 7. Operations

### 7.1 Filter, list and arguments
- Filtering is a pure function of the rows and the filter; no command is involved. Rows are kept in the order of the audit query.
- **Pages.** `qry:agent.audit` returns pages of 100 rows, newest first. The first request loads one page. "Load older" requests the next page of 100. The list holds at most 500 rows in memory; when a page would exceed 500, the oldest rows are dropped and the list shows the marker "older rows not shown; narrow the filter to see them". The marker is text, and the count of rows held is shown beside it.
- **Argument summary.** The summary is built from the argument object of the call by walking every nested object and array depth-first. A field the MCP owner marks secret is replaced by `***` at any depth, including inside arrays and inside objects that are themselves inside other objects; its value is never copied into the summary. The summary is cut to 200 characters; when cut, it ends with the marker `…` and `args_truncated` is `true`. The full argument object is not shown in this workspace.
- Secret fields are not revealed by any control in this workspace. There is no "show secrets" toggle.

### 7.2 Compare
- Compare sets the viewport to show the base revision and the agent's branch head (`cmd:viewport.compare_set`). The slider position is session state and goes from 0 to 1000 (permille of the wipe), clamped at both ends (REQ-UI-777).

### 7.3 Promote
- **Enablement rule.** The Promote control is enabled if and only if all four hold: the host connection is `Connected` (section 7.5); the session is `open`; the target head equals the expected head shown in the Agent changes panel; and the target head is an ancestor of the agent branch head (ADR-0803). Otherwise Promote is disabled and the reason is shown inline next to the control, using the first failing condition in this order: "not connected", "session closed", "target has diverged" (the target head differs from the expected head, or is not an ancestor of the agent head). Merge is deferred and is not offered.
- **Capability.** Promotion also requires the `branch.promote` capability for the human session (ADR-0804). A session without it shows the reason "promotion not permitted by policy", and the control is disabled.
- **States.** `Disabled(reason)` → (all conditions hold) `Enabled` → (Promote) `Promoting` (`cmd:branch.fast_forward` issued) → `Promoted` (one entry on the target) or `PromoteFailed(code)`. A change to any condition returns the state to `Disabled(reason)`. `PromoteFailed` shows the owner's error code inline; the target history is unchanged.
- Promote is one history entry on the target branch.

### 7.4 Session close and grants
- Close session: `cmd:agent.close`. The session's branch is kept. The row changes to `closed`. Close is enabled only for an `open` or `idle` session with a `Connected` host.
- Revoke: `cmd:permission.revoke` for one capability, or `cmd:permission.revoke_all` for the session. Revocation takes effect for the next call; a running call completes.

### 7.5 Host connection states
The host connection is one of four states, shown in the status bar:

| State | Meaning | Agent actions (Promote, Close, Revoke) |
|---|---|---|
| `HostRunning` | native host: the workspace and the agents share the process | enabled by their own rules |
| `NotPaired` | browser: no pairing with `eidovra-host` (ADR-0805) | disabled |
| `Connected` | browser: paired over loopback with the single-use token | enabled by their own rules |
| `Lost` | browser: paired, connection dropped; reconnecting | disabled |

Native builds are always `HostRunning`. In the browser, `NotPaired` and `Lost` disable the three actions with the reason "no host connection".

### 7.6 Browser without the host
- When the browser is `NotPaired` (ADR-0805), the Sessions panel shows "Not connected: run eidovra-host and pair" with the pairing instructions, the operations and changes panels show "no agent connected", and the Promote, Close and Revoke controls are disabled with that reason (REQ-UI-776). The workspace still shows the human session's own history.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Promote (enabled) | `cmd:branch.fast_forward` | one entry on the target |
| Close session button | `cmd:agent.close` | none (session lifecycle, not history) |
| Revoke button | `cmd:permission.revoke` | none (security state; audited) |
| Revoke all | `cmd:permission.revoke_all` | none (audited) |
| Compare set | `cmd:viewport.compare_set` | none (session) |
| Sync views | `cmd:viewport.sync_set` | none (session) |
| Session selector, filter, slider | none (session UI state) | none |
| Load older rows | `qry:agent.audit` (next page of 100) | not applicable |
| Capabilities view, contract | `qry:agent.capabilities`, `qry:agent.contract` | not applicable |
| Cancel a call's job | `cmd:job.cancel` | none |
| Pair or unpair a browser host | `cmd:agent.pair_browser`, `cmd:agent.unpair_browser` | none (audited) |

## 9. Focus and keyboard

- Opening the workspace focuses the sessions list; Up and Down move the row; Enter selects the session and refreshes the other panels.
- F5 refreshes the audit and session queries (native profile). The `browser` profile binds no refresh chord, because F5 is reserved for reload (platforms/browser-host.md section 9.1); the panels refresh automatically on each audit append and Enter on the sessions list refreshes them (index.md section 18, AC-UI-656.2).
- Ctrl+Shift+Enter on a selected agent change opens the entity in its owning workspace (session navigation only).
- Keymap context `Workspace:mcp_activity` holds the defaults (rebindable with `cmd:prefs.keymap_bind`; conflict domain this context and `Global`): Alt+1 Calls view, Alt+2 Capabilities view, Ctrl+Alt+C compare, Ctrl+Alt+P promote when enabled. Panel chords are in the panel files under `Panel:<id>`; none is added to `Global` or `Canvas` (`REQ-UI-2207`).
- Tab order: session selector, filter fields, operations list, changes list, viewport, permissions, buttons.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The jobs and log group of the left dock and the permissions and diagnostics group of the right dock become 24-point rails at the window edges.
- `H` minimal (640 to 719): step 3. The agent changes group is 120 high and opens as an overlay from its tab strip; the Promote control stays in the tool-options bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

- Native: the host is the native process; the workspace and the agents share one process. Connection state is `HostRunning`.
- Browser: the page is paired with `eidovra-host` over loopback with a single-use token (ADR-0805). The page shows the pairing state (section 7.5) and the same panels once paired. Agent sessions exist in the host; the browser runtime is the authority for browser projects (ADR-0805 consequence), so a browser project's agent changes appear only when that project is open in the page.

## 12. End-to-end walkthrough (autonomous agent review)

1. The user opens the workspace; the agent sessions list shows one session open with branch `agent/creatures-3f9a2c10`.
2. The operations table shows the newest page of 100 calls; the last 3 have outcome Refused `err:permission.denied` (a promote attempt the profile forbids).
3. The user selects the session; the agent changes list shows 18 commands on the branch.
4. The user presses Compare: the viewport shows the base and the agent head with the slider at 500.
5. The user presses Promote: the Promote control is enabled (connected, session open, target head matches the expected head and is an ancestor, capability held); `cmd:branch.fast_forward` applies; the target history gains one entry.
6. The user closes the session: `cmd:agent.close`; the branch is kept.

## 13. Requirements and acceptance criteria

### REQ-UI-770 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-770.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("mcp_activity")].
do := [open_workspace("ws.mcp_activity")].
expect := [region_rect("agent_sessions_and_mcp_operations", 1920, 1080) == rect(48, 56, 340, 480), region_rect("agent_sessions_and_mcp_operations", 1366, 768) == rect(48, 56, 340, 480), region_rect("agent_sessions_and_mcp_operations", 1024, 640) == rect(72, 56, 200, 560), region_rect("jobs_and_log", 1920, 1080) == rect(48, 541, 340, 515), region_rect("jobs_and_log", 1366, 768) == rect(48, 541, 340, 203), region_rect("jobs_and_log", 1024, 640) == rect(48, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(393, 56, 1162, 675), region_rect("doc_group", 1366, 768) == rect(393, 56, 608, 363), region_rect("doc_group", 1024, 640) == rect(277, 56, 518, 435), region_rect("viewport_comparison", 1920, 1080) == rect(393, 80, 1162, 651), region_rect("viewport_comparison", 1366, 768) == rect(393, 80, 608, 339), region_rect("viewport_comparison", 1024, 640) == rect(277, 80, 518, 411), region_rect("agent_changes", 1920, 1080) == rect(393, 736, 1162, 320), region_rect("agent_changes", 1366, 768) == rect(393, 424, 608, 320), region_rect("agent_changes", 1024, 640) == rect(277, 496, 518, 120), region_rect("revision_history_and_properties", 1920, 1080) == rect(1560, 56, 360, 500), region_rect("revision_history_and_properties", 1366, 768) == rect(1006, 56, 360, 500), region_rect("revision_history_and_properties", 1024, 640) == rect(800, 56, 200, 560), region_rect("agent_permissions_and_diagnostics", 1920, 1080) == rect(1560, 561, 360, 495), region_rect("agent_permissions_and_diagnostics", 1366, 768) == rect(1006, 561, 360, 183), region_rect("agent_permissions_and_diagnostics", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-770.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/mcp-activity.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("mcp_activity", Size)].
golden := stored_golden_image(workspace("mcp_activity"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.mcp_activity", Size)].
```

### REQ-UI-771 — Audit rows are shown exactly

- **Statement:** The operations table shows one row per audit record, in audit order, with no row added or removed by the view other than the drop of section 7.1.
- **Priority:** must

#### AC-UI-771.1 — Row equality and paging

- **Criterion:** For an audit of 600 records, the first page shows the 100 newest rows; "load older" twice shows rows 101 to 300 in order; each row's fields equal the record's fields.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("audit of 600 records")].
do := [open_operations_table(), load_older(), load_older()].
expect := [first_page_rows == audit_rows(1, 100), rows_after_two_load_older == audit_rows(101, 300), array.all(shown_rows, R => row_fields(R) == record_fields(audit_record_of(R)))].
```

#### AC-UI-771.2 — Drop marker

- **Criterion:** For an audit of 600 records loaded in full, the list holds 500 rows, the 100 oldest are dropped, and the marker "older rows not shown; narrow the filter to see them" is shown with the count 500.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("audit of 600 records loaded in full")].
do := [load_all_records()].
expect := [array.len(list_rows) == 500, list_rows == audit_rows(1, 500), drop_marker_text == "older rows not shown; narrow the filter to see them", drop_marker_count == 500].
```

### REQ-UI-772 — Secret arguments never display

- **Statement:** Argument fields marked secret by the MCP owner are displayed as `***` at any nesting depth and never in clear text; over-long summaries are marked as truncated.
- **Priority:** must

#### AC-UI-772.1 — Redaction

- **Criterion:** For a call whose argument has the secret mark, the args summary contains `***` in its place and does not contain the argument's value. The same holds for a secret field inside an object inside an array, at depth 3.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, mcp.call_with_secret_argument,
        holds(str.contains(args_summary(ws.mcp_activity.row_of_call(C)), "***")
              and (\+ str.contains(args_summary(ws.mcp_activity.row_of_call(C)), secret_value(C)))))
    & holds(str.contains(args_summary(ws.mcp_activity.row_of_call(ws.mcp_activity.call_secret_in_object_in_array(3))), "***")
            and (\+ str.contains(args_summary(ws.mcp_activity.row_of_call(ws.mcp_activity.call_secret_in_object_in_array(3))), ws.mcp_activity.secret_value_at_depth(3)))).
evidence := [universal, concrete].
```

#### AC-UI-772.2 — Truncation

- **Criterion:** An argument summary of 350 characters is cut to 200 characters, ends with `…`, and sets `args_truncated` to `true`; a summary of 200 characters or fewer sets it to `false`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(str.char_len(args_summary(ws.mcp_activity.summary_row(350))) == 200
              and str.ends_with(args_summary(ws.mcp_activity.summary_row(350)), "…")
              and args_truncated(ws.mcp_activity.summary_row(350)) == true)
    & all(N, ws.mcp_activity.short_summary_length, holds(args_truncated(ws.mcp_activity.summary_row(N)) == false)).
evidence := [concrete, exhaustive].
```

### REQ-UI-773 — Promote is enabled only for fast-forward

- **Statement:** Promote is enabled if and only if the host is connected, the session is open, the target head equals the expected head, the target head is an ancestor of the agent head, and the capability is held.
- **Priority:** must

#### AC-UI-773.1 — Enablement

- **Criterion:** For 5 cases (all conditions hold; target head not equal; not ancestor; host not connected; capability not held), the Promote control is enabled only in the first case, and each disabled case shows the reason named in section 7.3.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, mcp.promote_case,
        holds(ws.mcp_activity.promote_enabled(C) == (C == AllConditionsHold()))
        & (holds(C == TargetHeadNotEqual()) => holds(ws.mcp_activity.promote_reason(C) == Some("target has diverged")))
        & (holds(C == TargetNotAncestor()) => holds(ws.mcp_activity.promote_reason(C) == Some("target has diverged")))
        & (holds(C == HostNotConnected()) => holds(ws.mcp_activity.promote_reason(C) == Some("not connected")))
        & (holds(C == CapabilityNotHeld()) => holds(ws.mcp_activity.promote_reason(C) == Some("promotion not permitted by policy")))).
evidence := exhaustive.
```

### REQ-UI-774 — Promote is one entry

- **Statement:** A successful Promote adds exactly one history entry to the target branch.
- **Priority:** must

#### AC-UI-774.1 — Entry count

- **Criterion:** Promoting an agent branch of 18 commands adds exactly one entry to the target history.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent branch of 18 commands"), fixture("target branch with history")].
do := [press("Promote")].
expect := [target_history_entries_added == 1].
```

### REQ-UI-775 — Viewing never changes history

- **Statement:** Filter, compare, sync, slider and session selection change no history and no document state.
- **Priority:** must

#### AC-UI-775.1 — No change

- **Criterion:** After 100 of these interactions, the history head and the document canonical encoding are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, one_of(["filter", "compare", "sync", "slider", "session_selection"]))].
do := [apply(Interaction)].
expect := [history_head_after == history_head_before, document_canonical_encoding_after == document_canonical_encoding_before].
```

### REQ-UI-776 — Disconnected host disables agent actions with a reason

- **Statement:** When the host connection is `NotPaired` or `Lost`, Promote, Close and Revoke are disabled and each shows its reason as text.
- **Priority:** must

#### AC-UI-776.1 — Disabled

- **Criterion:** With no pairing, the three controls report disabled, each shows the text "no host connection", and the sessions panel shows the not-connected text of section 7.6.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("host connection NotPaired")].
do := [read_promote_control(), read_close_control(), read_revoke_control(), read_sessions_panel()].
expect := [promote_enabled == false, close_enabled == false, revoke_enabled == false, promote_reason == "no host connection", close_reason == "no host connection", revoke_reason == "no host connection", sessions_panel_text == "Not connected: run eidovra-host and pair"].
```

### REQ-UI-777 — Compare slider is bounded

- **Statement:** The compare slider position is an integer from 0 to 1000 inclusive.
- **Priority:** must

#### AC-UI-777.1 — Bounds

- **Criterion:** Dragging beyond either end clamps the value to 0 or 1000.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, mcp.slider_request, holds(P < 0 or P > 1000) => holds(slider_value(P) == (P < 0 -> 0 ; 1000))).
evidence := universal.
```

### REQ-UI-778 — Keyboard reach

- **Statement:** Session selection, filtering, comparison, promotion and closing are reachable by keyboard.
- **Priority:** must

#### AC-UI-778.1 — Keyboard only

- **Criterion:** A keyboard-only script selects a session, sets a filter, compares and promotes with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("mcp activity workspace with sessions"), keyboard_only(true)].
do := [select_session_by_keyboard(), set_filter_by_keyboard(), compare_by_keyboard(), promote_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:viewport.compare_set", "cmd:branch.fast_forward"]].
```

### REQ-UI-779 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-779.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.mcp_activity")].
expect := [width(region_rect("viewport_comparison", 1024, 640)) >= 480, height(region_rect("viewport_comparison", 1024, 640)) >= 320, width(region_rect("viewport_comparison", 1366, 768)) >= 480, height(region_rect("viewport_comparison", 1366, 768)) >= 320, width(region_rect("viewport_comparison", 1920, 1080)) >= 480, height(region_rect("viewport_comparison", 1920, 1080)) >= 320].
```

### REQ-UI-1140 — The capability list equals the host's catalogue
- **Statement:** The Capabilities view lists exactly the tools of `qry:agent.capabilities` with their mapping, read-only flag, dry-run support and required grant, and every tool of the generated catalogue appears once.
- **Priority:** must

#### AC-UI-1140.1 — Equality
- **Criterion:** For a host offering 300 tools the view shows 300 rows grouped by namespace in ascending name order, each row equal to the query row, with at most 8 overscan rows beyond the window, and a tool missing a grant of the selected session shows the grant name as text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("host offering 300 tools"), session_without_grant("export.write")].
do := [open_capabilities_view(), read_rows(), find_row("export_write")].
expect := [row_count == 300, rows_equal_query == true, order_ascending == true, overscan_rows_at_most == 8, missing_grant_text == "export.write"].
```

### REQ-UI-1141 — A pending transaction is previewed and not applied
- **Statement:** The Pending section shows what a dry run or an open transaction would change and applies nothing.
- **Priority:** must

#### AC-UI-1141.1 — Read only
- **Criterion:** For a dry-run result of 6 commands affecting 9 entities the section lists 6 commands and 9 entities, the history head is unchanged after viewing, and 0 command envelopes are sent by viewing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent dry run of 6 commands over 9 entities")].
do := [select_session(), open_pending_section()].
expect := [commands_listed == 6, entities_listed == 9, history_head_unchanged == true, envelopes == 0].
```

### REQ-UI-1142 — Cancelling a call cancels its job and is audited
- **Statement:** Cancel on a call row sends `cmd:job.cancel` for that call's job once and the audit records the outcome `cancelled`.
- **Priority:** must

#### AC-UI-1142.1 — Cancel
- **Criterion:** Cancelling a running export call sends 1 `cmd:job.cancel` envelope, the row's outcome becomes `cancelled` within 1000 ms, and a finished call's row has no Cancel control.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent call running an export job"), fixture("finished call")].
do := [press_cancel_on_running(), read_finished_row()].
expect := [cancel_envelopes == 1, outcome == "cancelled", ms_to_outcome_at_most == 1000, finished_row_has_cancel == false].
```

### REQ-UI-1143 — Staleness is shown while disconnected
- **Statement:** While the host is disconnected the session, capability and audit lists keep their last values, are marked stale as text, and no query is sent until reconnection.
- **Priority:** must

#### AC-UI-1143.1 — Stale
- **Criterion:** After the host disconnects, the three lists show the text "Stale: host disconnected" within 1000 ms, send 0 queries during 10 seconds, and after reconnection refresh once each.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("connected host with 3 sessions"), host_disconnects()].
do := [wait_ms(1000), wait_ms(10000), host_reconnects()].
expect := [stale_text == "Stale: host disconnected", queries_while_disconnected == 0, refreshes_after_reconnect == 3].
```

### REQ-UI-1144 — Keyboard reach of the capability and pending views
- **Statement:** The Capabilities view, Pending section and Cancel are reachable without a pointer.
- **Priority:** must

#### AC-UI-1144.1 — Keyboard only
- **Criterion:** A keyboard-only script switches to Capabilities, filters by name, opens the Pending section and cancels a running call with zero pointer events and sends only `cmd:job.cancel`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("host with running call"), keyboard_only(true)].
do := [switch_view_by_keyboard(), filter_by_keyboard(), open_pending_by_keyboard(), cancel_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:job.cancel"]].
```

## 14. Errors

`err:permission.denied` (SEC) and the MCP codes shown in the operations table (`err:agent.*`). The promote refusal reason uses the BRANCH owner's divergence code, shown inline next to Promote. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Operations rows announce time, session, tool, outcome and error code as text.
- Disabled controls carry their reason as text (section 3), not as a tooltip only.
- Keyboard-only use is complete (REQ-UI-778). Reduced motion removes the compare-wipe animation; the slider still moves in steps of 10 permille under the keyboard.

## 16. Test identifiers

### TEST-UI-770 — Layout, disconnected state, keyboard reach and floors

- **Verifies:** AC-UI-770.1, AC-UI-776.1, AC-UI-778.1, AC-UI-779.1
- **Method:** ui-interaction

### TEST-UI-771 — Audit paging, promote entry and read-only views

- **Verifies:** AC-UI-771.1, AC-UI-771.2, AC-UI-774.1, AC-UI-775.1
- **Method:** integration

### TEST-UI-772 — Redaction, truncation, promote enablement and compare bounds

- **Verifies:** AC-UI-772.1, AC-UI-772.2, AC-UI-773.1, AC-UI-777.1
- **Method:** unit

### TEST-UI-773 — Golden screenshots at three sizes

- **Verifies:** AC-UI-770.2
- **Method:** golden-image

### TEST-UI-1140 — Capabilities, pending preview, cancel, staleness and keyboard reach
- **Verifies:** AC-UI-1140.1, AC-UI-1141.1, AC-UI-1142.1, AC-UI-1143.1, AC-UI-1144.1
- **Method:** ui-interaction and integration
