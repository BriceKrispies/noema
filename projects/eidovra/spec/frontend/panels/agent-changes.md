# Agent-generated changes

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-450 to REQ-UI-454. Agent branches and promotion are MCP's
and PER's (ADR-0802, ADR-0803); the decision to use branch diffs and promotion is ADR-0966.

## ui:panel.agent_changes — Agent-generated changes

Reviews what an agent did on its experimental branch: the list of agent branches for the active document, the change
list of the selected branch against its base (revisions and the nodes, layers and cels they touch), and the review
actions Accept (`cmd:branch.fast_forward`), Reject (`cmd:branch.delete`) and Keep open. Accept is enabled only under the fast-forward rule.

### Layout (px)

```
+-- Agent changes: fox_sprite ------------------------------------------------------ [refresh] --+ 24
| Branches                 | Branch agent/a-7f-3a1c  (session agent-7f3a…)  base main @ r0409      |
| * a-7f-3a1c   4 rev  ✓  | Changes (6)                                                             | 20
|   b2-01f0    2 rev  !  |   + layer  "Shading"                          created                    | 20
|                          |   ~ layer  "Outline"   opacity 255 → 200       modified                  | 20
|                          |   ~ cel    Outline @ frame 3   pixels 14 changed                       | 20
|                          | Target head r0412 · ancestor of the branch · 7 calls recorded · Accept ok | 20
|                          | [ Accept ]   [ Reject ]   [ Keep open ]                                  | 24
+------------------------------------------------------------------------------------------------------+
```

- Branch list 176 px; change list flexible; rows 20 px.

### Window sizes

Workspace `ui:ws.mcp_activity` (`workspaces/mcp-activity.md`): the group "Centre bottom" with the tabs `agent_changes`.
The panel body is the group rectangle below its 24 px tab strip. The panel header is 24 px, the target line 20 px and the
button row 24 px; the branch and change lists share what is left, with the "Changes" header (20 px) above the change rows.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 385, 736, 1170, 320 | Body 296. Lists area 228 px: 11 branch rows of 20 px in the 176 px branch list; the change list shows 10 rows after its header. |
| 1366×768 | 385, 424, 616, 320 | Body 296, as at 1920×1080: 11 branch rows; 440 px change list with 10 rows. |
| 1024×640 | 269, 496, 526, 120 | Not a rail: the group is 120 high. Body 96: header 24 and button row 24 leave 48 px, 2 rows. The target line moves into the tooltip of the branch and the Accept, Reject and Keep open buttons stay visible. |

- Status glyph per branch: ✓ promotable (the target head is an ancestor of the branch head, by the rule of the Data source), ! diverged (the
  ADR-0803 recovery choices apply), · no changes.

### Data source (CR-1 with PER and MCP)

- `qry:agent.sessions` for session and branch, `qry:agent.session` for the grants and experimental branch.
- Branch diff: `qry:revision.diff` between the branch head and its base (PER, CR-1); change kinds (created, modified,
  deleted) grouped by node, layer, cel and other object kinds.
- `qry:branch.list` (PER) for each branch's `head`, `base` and `bound_by_session`, and the head of the target branch. A branch whose `head` equals its `base` has no changes.
- Ancestor relation (DEF-UI-R11-563). No query returns it as one value, so the panel derives it from `qry:revision.list { document, branch: agent branch, cursor, limit: 1000 }` (PER, first-parent order, newest first): the target head is an ancestor of the branch head exactly when it appears in the pages of that list, which the panel reads from the first page onward and stops at the revision found or at the end of the list, at most `ANCESTRY_PAGES_MAX = 4` pages. A list that ends without the target head means "diverged"; `err:branch.history_not_loaded` or a fourth page without the head means "unknown": the status word is "unknown", Accept is disabled with the reason "History not loaded; load the branch to compare" and the error line shows the code. The rule follows first parents only and is a display aid: PER's walk and its refusal `err:branch.not_fast_forward` stay authoritative, and a refusal is shown in the error line.
- The commands the branch recorded are `HostSnapshot.agent_audit` (the host-answered `qry:agent.audit`, `_interfaces.md` C-30, CR-6; ADR-0026): the panel shows "N calls recorded" from the entries of the branch's session. `Refused` shows the line "Calls unavailable: err:permission.denied" in place of the count, `NotRunning` shows no count; neither changes the change list or the Accept rule (AC-UI-304.4).

### Controls

| Control | Command |
|---|---|
| Accept | `cmd:branch.fast_forward` `{ document, source: agent branch, target: base branch, expected_head }` (PER). MCP's tool `promote` composes this command (ADR-0803; DEF-UI-R1-314, DEF-MCP-R1-301). Fast-forward only. Enabled only when the target head is an ancestor of the branch head (Data source) and the agent session of the branch is not open (see below) |
| Reject | `cmd:branch.delete` `{ document, branch }` (PER) after confirmation |
| Keep open | `local:` (view state; the branch stays) |
| Refresh | `qry:branch.list` and `qry:revision.diff` re-read (no envelope) |
| Select a change | `cmd:selection.set`: a change row selects its node or layer in `selection.items` (one envelope) |

Accept on a diverged target is not sent.

Expected head and open sessions (DEF-UI-R1-347, DEF-UI-R11-563). `expected_head` is the head of the target branch in the `qry:branch.list` answer of the epoch that computed the enable state; the panel keeps no copy across epochs, and a command that changes the target moves the epoch, so the next frame recomputes the state and the value. The equality of the expected head with the target head is therefore not a panel rule; the check that has meaning is PER's, at apply time: when the target moved between the click and the apply, PER refuses with `err:branch.head_moved` (details `expected`, `actual`) and the error line shows it. It is sent as the payload field `expected_head`; no separate envelope precondition is added for this command. While the agent session of the branch is open (`qry:agent.session` reports `open`), the agent may still write to the branch, and PER refuses fast-forward of a branch checked out by an agent (`err:branch.checked_out_by_agent`). Accept is therefore disabled with the reason "The agent session is still open; close it to accept" in that state, and a refusal that still arrives shows `err:branch.checked_out_by_agent` in the error line. The panel shows the ADR-0803 recovery choices as a list of commands the user
may run from the history panel (`branch.create`, `branch.checkout`), each as its own command; the panel never merges.

### Selection

Branch rows are panel-local. Change rows select their node or layer through `selection.items` (shared rules).

Virtualization: a document can have more than 200 changes on one branch (a long session can touch many cels). The change list renders only its `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. The list is limited to 65 536 rows (`common.md` §9.3); beyond that it shows "Showing the first N changes. Refine the branch." in its error region. The branch list is not virtualized beyond its window of 11 rows.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no agent branches | "No agent has changed this document." |
| Empty: branch with no changes | "This branch has no changes against its base." |
| Loading | "Loading..." in the change list area, shown after 150 ms (`common.md` §2) |
| Stale | "Out of date: the change list is from the last branch read. It refreshes at the next epoch." |
| Partial | Not applicable: `qry:branch.list` answers in one query. The ancestry walk stops at `ANCESTRY_PAGES_MAX` = 4 pages, and the state then becomes "Unknown ancestry" |
| Diverged target | Status word "diverged"; Accept disabled; reason "The target moved since the agent branched. Create a branch from the current head to compare." |
| Unknown ancestry | Status word "unknown"; Accept disabled; reason "History not loaded; load the branch to compare" |
| Agent session open | Accept disabled; reason "The agent session is still open; close it to accept." |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Accept | the reasons of the rows above (diverged, unknown, session open) |
| Reject, Copy branch name | "Select a branch first." |
| Select in document | "Select a change row first." |

### Context menu

Branch: Accept, Reject, Keep open, Copy branch name. Change row: Select in document, Show revision.

### Keyboard

Branch list: Up and Down. Tab moves to the change list, then the action buttons. Enter on Accept sends the fast-forward only
when enabled. Escape closes a confirmation.

Keymap context: Up, Down, Enter and Escape are default bindings of commands in the keymap context `Panel:ui:panel.agent_changes` (ADR-1515). Enter on Accept is the default of `cmd:branch.fast_forward` and is sent only when Accept is enabled. Users rebind these with `cmd:prefs.keymap_bind`; the conflict domain is this panel context, and the workspace context `Workspace:ui:ws.mcp_activity` binds none of them. None is browser-reserved (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N), so the browser profile binds the same chords. Accept and Reject have no default chord.

### Accessibility

Each branch is a `listitem` named with its session, revision count and status word ("promotable", "diverged", "no
changes"). The status glyph is never the only cue.

- The branch list is named "Agent branches, <N> branches"; the change list is named "Changes, <M> changes against <base>".
- Selection: choosing a branch announces "Branch <name>, <status word>" once; a change row selection announces nothing beyond its selection of the node or layer.
- Non-colour cues: the status glyph is paired with the status word as text; a change kind is written as text ("created", "modified", "deleted") beside the `+` and `~` marks; a disabled Accept carries its reason as its description.
- Reduced motion: the Accept and Reject confirmations appear instantly; no easing.

### Native and browser

Identical. Accept and Reject are the same commands in both builds.

### REQ-UI-450 — Branch list and status
- **Statement:** The branch list shows each agent branch of the active document with its revision count and status word ("promotable", "diverged", "no changes" or "unknown") from the ancestor rule of the Data source.
- **Priority:** must

#### AC-UI-450.1 — Status word
- **Criterion:** For a promotable branch, a diverged branch and a branch with no changes, the status words are "promotable", "diverged", "no changes" with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.status_word(Promotable()) == "promotable" and ui.status_word(Diverged()) == "diverged" and ui.status_word(NoChanges()) == "no changes").
evidence := concrete.
```

### REQ-UI-451 — Accept follows the fast-forward rule
- **Statement:** Accept is enabled exactly when the target head is an ancestor of the branch head by the rule of the Data source and the branch's agent session is not open; when enabled it sends one `cmd:branch.fast_forward` whose `expected_head` is the target head of the answer that decided the state.
- **Priority:** must

#### AC-UI-451.1 — Enable rule
- **Criterion:** Over 100 generated histories (target head on the first-parent chain of the branch; off the chain; on the chain beyond 4 pages; history not loaded) crossed with the session open and closed, Accept is enabled in exactly the configurations satisfying the rule, with zero mismatches; enabled Accept sends one envelope whose `expected_head` equals the target head in the answer, and a scripted `err:branch.head_moved` refusal shows in the error line with the head unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, ui.session_state, all(H, ui.accept_case,
        (holds(ui.accept_enabled(H, O) == (ui.target_head_is_ancestor(H) and O == Closed())))
        & (holds(ui.accept_enabled(H, O)) => holds(ui.accept_envelope_count(H, O) == 1 and ui.accept_expected_head(H, O) == ui.answer_target_head(H)))
        & (holds(ui.accept_enabled(H, O)) => holds(ui.error_line_after_refusal(H, O, Err("branch.head_moved")) == Err("branch.head_moved") and ui.branch_head_after_refusal(H, O) == ui.branch_head(H))))).
evidence := sampled_each(gen.AcceptCaseOfSession, 100).
```

### REQ-UI-452 — Reject confirms
- **Statement:** Reject sends `cmd:branch.delete` only after a confirmation naming the branch.
- **Priority:** must

#### AC-UI-452.1 — Gate
- **Criterion:** Cancel sends zero envelopes; OK sends one discard for the named branch.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [reject_confirmation(branch("a-7f-3a1c"))].
do := [click(reject), click(cancel), click(reject), click(ok)].
expect := [envelopes_after_cancel == 0, discards_after_ok == 1, discard_branch == branch("a-7f-3a1c")].
```

### REQ-UI-453 — Change list from diff
- **Statement:** The change list shows each change of `qry:revision.diff` with its kind, its object, and the summary count, grouped by object kind.
- **Priority:** must

#### AC-UI-453.1 — Counts
- **Criterion:** For a diff of 1 created layer, 1 modified layer and 1 modified cel with 14 pixels, the list shows 3 changes and the cel line reads "pixels 14 changed".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.change_count(ui.revision_diff([Created(Layer()), Modified(Layer()), Modified(Cel(14))])) == 3 and ui.cel_line_text(ui.revision_diff([Created(Layer()), Modified(Layer()), Modified(Cel(14))])) == "pixels 14 changed").
evidence := concrete.
```

### REQ-UI-454 — Change selection is one selection command
- **Statement:** Clicking a change row that names a node or layer sends one `selection.set` and nothing else.
- **Priority:** must

#### AC-UI-454.1 — One selection envelope
- **Criterion:** Clicking 10 change rows sends 10 `selection.set` envelopes and zero other envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [change_rows(10), each_row_names_node_or_layer()].
do := [repeat(10, click(change_row()))].
expect := [selection_set_envelopes == 10, other_envelopes == 0].
```

### REQ-UI-1250 — Agent changes states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.agent_changes`.
- **Priority:** must

#### AC-UI-1250.1 — States, sizes and context
- **Criterion:** The states no-agent-branches, no-changes, loading, diverged, unknown-ancestry and session-open render the exact texts of the States table (string equality, 6 of 6); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 385,736,1170,320, 385,424,616,320 and 269,496,526,120 at tolerance 0; the branch rows are 11, 11 and 2 and the change rows are 10, 10 and 2 at those sizes; Up, Down, Enter and Escape are bound in `Panel:ui:panel.agent_changes` and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.agent_changes"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_branches", "no_changes", "loading", "diverged", "unknown_ancestry", "session_open"]), read_group_rects(), read_branch_rows(), read_change_rows(), read_keymap_context(["Up", "Down", "Enter", "Escape"])].
expect := [state_texts == table_texts, group_rects == [[385, 736, 1170, 320], [385, 424, 616, 320], [269, 496, 526, 120]], branch_rows == [11, 11, 2], change_rows == [10, 10, 2], keymap_context == "Panel:ui:panel.agent_changes", reserved_chords_bound == 0].
```

### TEST-UI-1250 — Agent changes states, sizes and keymap context
- **Verifies:** AC-UI-1250.1
- **Method:** ui-interaction

### TEST-UI-450 — Status words
- **Verifies:** AC-UI-450.1
- **Method:** unit

### TEST-UI-451 — Fast-forward enable rule
- **Verifies:** AC-UI-451.1
- **Method:** property

### TEST-UI-452 — Discard gate
- **Verifies:** AC-UI-452.1
- **Method:** ui-interaction

### TEST-UI-453 — Change counts
- **Verifies:** AC-UI-453.1
- **Method:** unit

### TEST-UI-454 — Selection envelopes
- **Verifies:** AC-UI-454.1
- **Method:** ui-interaction
