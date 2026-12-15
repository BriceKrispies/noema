# Revision history

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-430 to REQ-UI-434. Revisions, branches and history
are PER's (`persistence/`, ADR-0499 for undo). Their commands and queries are defined by PER and named here as
`persistence/commands-history-revision-branch.md` names them; CR-1 in `_interfaces.md` is satisfied by those definitions.

## ui:panel.revision_history — Revision history

Shows the history of the active document as a list of revisions (the DAG flattened along the current branch,
with side branches shown as indented children), the undo cursor position, and a comparison of two revisions. It
is the place to undo or redo to a point, jump to a revision, and compare two states side by side.

### Layout (px)

```
+-- History: fox_sprite  ·  branch main  ·  undo limit 100 ---------------------- [compare] --+ 24
| rev        author      time         summary                                                | 20
| * r0412    user        10:42        Set opacity 80 %                       <- cursor       | 20
|   r0411    user        10:41        Draw stroke (14 samples)                                | 20
|   r0410    agent-7f    10:33        Add layer "Shading"            (branch agent/a-7f)      | 20
|   r0409    user        10:30        Create sprite                                           | 20
+----------------------------------------------------------------------------------------------+
| Compare: r0410 ↔ r0412      [side by side]  [diff only]                                      | 20
+----------------------------------------------------------------------------------------------+
```

- Row 20 px; columns: revision id (8 hex chars), author (session name), time (local, metadata), summary (flexible).
- The cursor row has a 2 px accent bar at its left edge and the `*` mark.
- Undo-redo cursor and the limit come from PER (`OpenDocument::cursor`).

### Window sizes

The panel sits in three workspaces, one row group for each. The panel body is the group rectangle below its 24 px tab strip.
The list area is the body less the 24 px panel header and the 20 px compare line, in rows of 20 px.

| Workspace | Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|---|
| `ui:ws.asset_management` (`workspaces/asset-management.md`, group "Right bottom", tabs `scene_revision_compare`, `revision_history`) | 1920×1080 | 1580, 561, 340, 495 | Body 471. List area 427: 21 rows. |
| | 1366×768 | 1026, 561, 340, 183 | Body 159. List area 115: 5 rows. |
| | 1024×640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: body 536, list area 492: 24 rows. |
| `ui:ws.material_lighting` (`workspaces/material-lighting.md`, group "Right bottom", tabs `gen_bake`, `performance`, `revision_history`) | 1920×1080 | 1580, 541, 340, 515 | Body 491. List area 447: 22 rows. |
| | 1366×768 | 1026, 541, 340, 203 | Body 179. List area 135: 6 rows. |
| | 1024×640 | rail 1000, 56, 24, 560 | Overlay 200 wide and 560 high, as above: 24 rows. |
| `ui:ws.mcp_activity` (`workspaces/mcp-activity.md`, group "Right top", tabs `revision_history`, `properties`) | 1920×1080 | 1560, 56, 360, 500 | Body 476. List area 432: 21 rows. |
| | 1366×768 | 1006, 56, 360, 500 | Body 476. List area 432: 21 rows. |
| | 1024×640 | 800, 56, 200, 560 | Not a rail: body 536, list area 492: 24 rows. At 200 wide the compare line wraps to two lines (40 px), so the list area is 472 and shows 23 rows. |

### Data source (CR-1)

- `qry:history.list` (revisions of the document's branch and cursor), `qry:revision.get` (one revision's metadata and
  command summary), `qry:revision.diff` (changes between two revisions, for the compare view).
- Branch names from `qry:branch.list` (the agent branches are shown here too, read-only, with their session name).

### Controls

| Control | Command |
|---|---|
| Undo, Redo (header buttons and shortcut) | `cmd:history.undo`, `cmd:history.redo` (PER; session cursor, not a revision) |
| Jump to a revision (double-click) | `cmd:history.goto` (PER, `persistence/commands-history-revision-branch.md`; DEF-UI-R1-314) |
| Compare two rows (Ctrl-click second row) | view only; reads `qry:revision.diff` |
| Create a branch at a revision | `cmd:branch.create` (PER) |
| Switch branch | `cmd:branch.checkout` (PER) |
| Merge into (context menu of a branch row, "Merge into <branch>") | `cmd:branch.merge` (PER) |

When `cmd:branch.merge` returns `err:branch.merge_conflict`, the panel shows the conflict block, and the head of neither branch changes (ADR-1643 item 31):

| ID | Control | Effect |
|---|---|---|
| `ui:panel.revision_history.conflicts` | The conflict block: one line per conflict, `path — reason` | none |
| `ui:panel.revision_history.conflicts.edit_target` | Button `Edit target` | `cmd:branch.checkout` of the target branch; the block closes |
| `ui:panel.revision_history.conflicts.discard_source` | Button `Discard source` | `cmd:branch.delete` of the source branch after the confirmation of the delete |

Jumping and checkout are not undoable as document edits; they move the cursor and the branch, and the panel labels the
result "Jumped to r0410". A jump with unsaved changes asks the dirty prompt of `project-explorer.md` first.

### Selection

Revision rows are panel-local (a revision is not a domain selection). The two compared rows are the compare pair.

Virtualization: a history can exceed 200 revisions (the undo limit can be configured above 200). The list renders only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. The list is limited to 65 536 rows (`common.md` §9.3); beyond that the footer shows "Showing the newest N revisions." and the older ones are not listed.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no document | "No document is active. Open or create a document." |
| Empty: only the creation revision | "No edits yet." |
| Loading | "Loading..." in the list area, shown after 150 ms (`common.md` §2) |
| Undo limit reached | Footer note "History holds the last N steps", N = the configured limit returned with `qry:history.list` (DEF-UI-R1-350; default 100, set by `cmd:history.configure`) |
| Partial | When `qry:history.list` returns a page with more revisions, the footer shows "More revisions. Scroll to load them." and the next page is requested on scroll |
| Stale | The cursor mark shows the cursor of the last `qry:history.list` answer; the mark moves when the new answer arrives |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Undo | "Nothing to undo." |
| Redo | "Nothing to redo." |
| Jump to a revision, Jump here | "This is the current revision." |
| Compare | "Select two revisions to compare." |
| Switch branch | "This is the active branch." |

### Context menu

Jump to here; Compare with current; Create branch here; Copy revision id.

### Keyboard

Listbox model; Enter jumps (with the dirty prompt rule); Ctrl+Z and Ctrl+Y are the shell's undo and redo, handled
by `cmd:history.undo` and `cmd:history.redo` through the keymap.

Keymap context: Enter, the arrow keys, Ctrl-click and Home and End are default bindings of commands in the keymap context `Panel:ui:panel.revision_history` (ADR-1515), and users rebind them with `cmd:prefs.keymap_bind`; the conflict domain for them is this panel context. Ctrl+Z and Ctrl+Y are bound in the `Global` context, not in the panel context, so their conflict domain is `Global`. None of these chords is browser-reserved (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N), so the browser profile binds the same chords.

### Accessibility

Rows are `listitem` with the summary in the name; the cursor row is announced "current".

- The list's name is "Revision history, branch <name>, <N> revisions".
- Selection: a jump announces once "Jumped to <revision id>" in the polite live region; moving focus between rows announces nothing; the compare pair announces once when the second row is chosen ("Comparing <A> and <B>").
- Non-colour cues: the cursor row carries the `*` mark and the text "current"; an agent branch row is labelled with its session name as text, not colour.
- Reduced motion: the cursor bar is a static 2 px bar with no movement animation; the compare view opens instantly.

### Native and browser

Identical.

### REQ-UI-430 — History list
- **Statement:** The list shows the revisions of `qry:history.list` for the active branch in order, with the cursor marked and agent branches labelled by session name.
- **Priority:** must

#### AC-UI-430.1 — Order and cursor
- **Criterion:** For a history of 4 revisions with the cursor at the newest, rows are newest first and only the top row carries the cursor mark, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(view.history_rows(view.history_with_cursor_at_newest(4))) == 4 and view.history_row_revisions(view.history_rows(view.history_with_cursor_at_newest(4))) == view.history_revisions_newest_first(view.history_with_cursor_at_newest(4)) and view.history_cursor_mark_rows(view.history_rows(view.history_with_cursor_at_newest(4))) == [0]).
evidence := concrete.
```

### REQ-UI-431 — Undo and redo are the only cursor moves
- **Statement:** Undo, redo and jump send only the PER history commands (`cmd:history.undo`, `cmd:history.redo`, `cmd:history.goto`), and the cursor shown equals the cursor stored by PER after each.
- **Priority:** must

#### AC-UI-431.1 — Cursor equality
- **Criterion:** After 50 scripted undo, redo and jump actions, the panel's cursor equals `qry:history.list`'s cursor with zero mismatches.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document(), scripted_actions(50)].
do := [apply_each_action(50)].
expect := [panel_cursor == cursor(qry:history.list(document())), mismatches == 0].
```

### REQ-UI-432 — Jump with unsaved changes asks first
- **Statement:** A jump when the document is dirty shows the Save, Discard, Cancel prompt before sending `cmd:history.goto`.
- **Priority:** must

#### AC-UI-432.1 — Prompt gate
- **Criterion:** Cancel sends zero envelopes; each of the other two answers sends one `cmd:history.goto` envelope after its action (Save: the `cmd:project.save` then goto transaction of `project-explorer.md`, as one `cmd:txn.apply`).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dirty_document(), jump_target("r0410")].
do := [jump(), choose("Cancel"), jump(), choose("Save"), jump(), choose("Discard")].
expect := [cancel_envelopes == 0, save_envelope == cmd:txn.apply([cmd:project.save(), cmd:history.goto("r0410")]), discard_goto_envelopes == 1, discard_envelope == cmd:history.goto("r0410")].
```

### REQ-UI-433 — Compare is read-only
- **Statement:** The compare view reads `qry:revision.diff` and sends no command.
- **Priority:** must

#### AC-UI-433.1 — No envelopes
- **Criterion:** Opening, closing and switching side-by-side and diff-only modes sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [revision_history_open(), two_rows_compared()].
do := [open_compare(), close_compare(), switch_mode("side by side"), switch_mode("diff only")].
expect := [envelopes_sent == 0].
```

### REQ-UI-434 — Undo limit note
- **Statement:** The footer shows the undo-limit note when the history holds the configured limit of steps, which is the value returned by `qry:history.list` (default 100).
- **Priority:** must

#### AC-UI-434.1 — Note at limit
- **Criterion:** With the limit configured to 250 (`cmd:history.configure`), 250 undoable steps show the note "History holds the last 250 steps" and 249 steps do not show it; with the default limit of 100 the note shows "last 100 steps" at 100 steps.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(view.history_footer_note(view.history_with_steps(250, 250)) == Some("History holds the last 250 steps") and view.history_footer_note(view.history_with_steps(249, 250)) == None() and view.history_footer_note(view.history_with_steps(100, 100)) == Some("History holds the last 100 steps")).
evidence := concrete.
```

### REQ-UI-1247 — Revision history states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle in each of its three workspaces at each window size is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.revision_history`.
- **Priority:** must

#### AC-UI-1247.1 — States, sizes and context
- **Criterion:** The states no-document, only-creation-revision and loading render the exact texts of the States table (string equality, 3 of 3); the group rectangles at 1920x1080 are 1580,561,340,495 (`ui:ws.asset_management`), 1580,541,340,515 (`ui:ws.material_lighting`) and 1560,56,360,500 (`ui:ws.mcp_activity`), and at 1366x768 are 1026,561,340,183, 1026,541,340,203 and 1006,56,360,500, at tolerance 0; the visible list rows at 1920x1080 are 21, 22 and 21 and at 1366x768 are 5, 6 and 21; the chords Enter, Up, Down, Ctrl-click, Home and End are bound in `Panel:ui:panel.revision_history`, Ctrl+Z and Ctrl+Y are bound in `Global`, and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.revision_history"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_document", "only_creation", "loading"]), read_group_rects(["ui:ws.asset_management", "ui:ws.material_lighting", "ui:ws.mcp_activity"]), read_list_rows(), read_keymap_context(["Enter", "Up", "Down", "Ctrl-click", "Home", "End"])].
expect := [state_texts == table_texts, group_rects_1920 == [[1580, 561, 340, 495], [1580, 541, 340, 515], [1560, 56, 360, 500]], group_rects_1366 == [[1026, 561, 340, 183], [1026, 541, 340, 203], [1006, 56, 360, 500]], list_rows_1920 == [21, 22, 21], list_rows_1366 == [5, 6, 21], keymap_context == "Panel:ui:panel.revision_history", global_chords == ["Ctrl+Z", "Ctrl+Y"], reserved_chords_bound == 0].
```

### TEST-UI-1247 — Revision history states, sizes and keymap context
- **Verifies:** AC-UI-1247.1
- **Method:** ui-interaction

### TEST-UI-430 — History list
- **Verifies:** AC-UI-430.1
- **Method:** unit

### TEST-UI-431 — Cursor
- **Verifies:** AC-UI-431.1
- **Method:** integration

### TEST-UI-432 — Jump prompt
- **Verifies:** AC-UI-432.1
- **Method:** ui-interaction

### TEST-UI-433 — Compare read-only
- **Verifies:** AC-UI-433.1
- **Method:** ui-interaction

### TEST-UI-434 — Limit note
- **Verifies:** AC-UI-434.1
- **Method:** unit
