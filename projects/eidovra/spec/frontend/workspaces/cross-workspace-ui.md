# Cross-workspace UI — search, switching, shortcuts, progress and diagnostics

Area `UI`. Index: [index.md](index.md). Identifier block REQ-UI-1150..1158. Mockup: [../mockups/x-global-search-progress.svg](../mockups/x-global-search-progress.svg). Shared rules: [shared-rules.md](shared-rules.md). Written for WG-6849 slice `uib`, phase B (brief sections 11 and 12).

This file specifies how the shell presents what belongs to no single workspace. It defines no command, query or domain rule: the behaviour is owned by `application-shell/arch-workspace-system.md` (REQ-UI-2204 progress and cancellation, REQ-UI-2205 diagnostics, REQ-UI-2206 global search, REQ-UI-2207 keymap shadowing, REQ-UI-2209 every control names its command, REQ-UI-2210 virtualization), `application-shell/command-palette.md`, `application-shell/dialogs-notifications-progress.md` and `application-shell/docking.md`. Where this file restates a rule it cites the owner and the owner's text wins. Queries and commands the UI needs that do not exist yet are in `tools/eidovra-spec/requests-WG-6849-uib-b.md`.

## 1. Global search and the command palette

One palette with scope chips and typed result rows (owner decision 2026-12-12). The palette opens with Ctrl+K (`cmd:ui.palette_open`) and is the same surface as the command palette; it is not a second search window.

- **Layout.** Field 32 points high, rows 28, width 560, top edge at 15 % of the work area (`command-palette.md`). Directly under the field is a chip row of 24 points: All, Commands, Settings, Panels, Assets, Documents, Layers, Nodes, Scene objects, Bones, Tags, then a scope toggle chip Project or Document. The chip row scrolls horizontally when it does not fit; at 1024 wide all chips remain reachable by Tab and by the arrow keys.
- **Chips map to the query.** The query is `qry:ui.palette_search` with `kinds` and `scope`. All sends every kind; one chip sends that one kind; chips are multi-select with Ctrl+click or Ctrl+Space; the scope chip sends `Project` or `ActiveDocument`. Prefixes: `>` selects the Commands chip, `@` selects Assets, Documents, Layers, Nodes, Scene objects and Bones, `#` selects Tags; typing a prefix sets the chips and deleting the prefix does not clear them. The palette query `qry:ui.palette_search` is the Commands part of the result and is unchanged (the naming of its `scope` field is request R-4).
- **Result rows are typed.** Each row shows a 16-point kind glyph, the label with matched ranges emphasised and underlined (not colour alone), the path or owner in secondary text, and on the right the shortcut for a Command row or the document name for an object row. Rows of a kind are grouped under a 20-point group header only when All is active; the order inside the list is the query's order (score descending, id ascending), headers only label runs of that order.
- **Activation.** Enter or click does what REQ-UI-2206 says for the kind: a Command row runs the command (or opens its form); a Setting row opens Preferences at that setting; a Panel row opens the panel (`cmd:panel.open`); an object row selects it (`cmd:selection.set`), activates the workspace that owns it (`cmd:workspace.activate`) and reveals it. Ctrl+Enter on an object row opens it in its owning workspace without leaving the current selection. Shift+Enter on an Asset row reveals it in the Asset browser of the Asset management workspace.
- **Limits and paging.** The first page is 50 rows; more rows load as the list scrolls up to the query limit 200; at the limit the footer reads "Showing the first 200. Refine the search." Virtualization follows REQ-UI-2210.
- **Window sizes.** At 1920×1080 the palette is 560 × 480 at x 680, y 162; at 1366×768 it is 560 × 420 at x 403, y 115 (the work area is the reference of `types.md` section 9.1a); at 1024×640 it is 560 × 336 at x 232, y 96 (top at 15 % of 560 = 84, plus the 12-point offset of the shell). Rows visible: 15, 13 and 10 at the three sizes (palette height minus field 32 and chip row 24, divided by 28, rounded down).

### States of the palette (exact text)

| State | Text and behaviour |
|---|---|
| Empty query | The field placeholder reads "Search commands, assets, layers, settings"; below it the 8 most recent items are listed under the header "Recent"; with no history the list reads "Nothing searched yet. Type to search." |
| Loading | After 150 ms without results the list shows "Searching…" and the field keeps focus; the previous rows stay until the new rows arrive |
| Results | The rows of the query, the count in the footer: "N results" (singular "1 result") |
| No results | "No results for "<text>". Try another word, or remove a chip." with the chips staying active |
| Blocked | While a modal dialog is open the shortcut does nothing and the status bar says "Close the dialog to search." (`err:ui.palette_blocked_by_modal` is the owner's code) |
| Error | Any other error is shown in the footer as the code and its text, with Retry |

### Keymap context

`Global` holds Ctrl+K (open palette), Ctrl+Shift+P (open palette with the Commands chip, the pixel editor-style spelling) and F1 (open palette with the Settings chip, "Help and settings"). While a tooltip target exists, `F1` is instead the explain key `cmd:ui.explain` of the context `Tooltip`, which is looked up before `Global` and exists only then (`design-system/chrome.md` section 3.4, ADR-1553); with no target `F1` is the palette key as before. While the palette is open the context is `Panel:palette`: Up and Down move the row, PageUp and PageDown move by a page, Tab moves from the field to the chip row to the list, Escape closes (ADR-0957), Ctrl+1 to Ctrl+9 toggle the first nine chips.

## 2. Workspace switching

- **Switcher.** The workspace tabs of the top bar (`application-shell/docking.md`) list the workspaces of `qry:workspace.list` in the order of the preset list; the active one is marked by a 2-point underline and the word "active" for assistive technology. Activating a tab is `cmd:workspace.activate`. At 1366 wide the strip holds 8 tabs of 140 points and the rest are in an overflow list opened by the last tab "More"; at 1024 wide it holds 5 tabs of 120 points.
- **Chords.** Alt+1 to Alt+9 activate the first nine workspaces in the order of the list (`Global`; workspace-local chords are never Alt+digit, so the nine are free: the material and lighting workspace therefore uses Alt+Shift+digit for its own, see `material-lighting.md` section 9). Ctrl+Alt+Left and Ctrl+Alt+Right move to the previous and next workspace and wrap at the ends. Both are rebindable with `cmd:prefs.keymap_bind`.
- **Switching keeps the work.** Switching changes only the arrangement (`REQ-UI-2201`): the open panels, selection, active tool, playhead and unsaved edits remain; a running job continues; the status bar names the workspace for 1500 ms ("Asset management").
- **Per-workspace preferences.** Panel sizes, the active tab of each group and the collapsed flags persist per workspace in the schema-1 workspace record with optional fields (owner decision); Reset layout is `cmd:workspace.reset_layout`.

### States of the switcher

| State | Text and behaviour |
|---|---|
| No project open | Tabs are enabled except those that need a document; a disabled tab shows "Open a project first" as its reason text beside the strip tooltip and in the accessible name |
| Switching | Under 100 ms nothing is shown; beyond it the target tab shows a 2-point progress underline |
| Error | A refusal from `cmd:workspace.activate` is shown in the status bar with the code; the active workspace is unchanged |

## 3. Shortcuts and the keymap

- **One chord, one command per context.** A chord is resolved by context in this order: `Panel:<id>` of the focused panel, `Workspace:<id>` of the active workspace, then `Timeline`, `Canvas`, `Hold` where they apply, then `Global`. A binding in a more specific context shadows a less specific one only for the contexts that exist at that moment, and no workspace or panel binding may shadow a drawing key of `Canvas` (REQ-UI-2207).
- **Default chords follow pixel editor conventions** (owner decision): tool letters on `Canvas`, Ctrl+Z, Ctrl+Shift+Z, Ctrl+S, Ctrl+Shift+S, Ctrl+K for the palette in place of the pixel editor's Ctrl+P, Space for pan, Tab for hiding docks, F1 for help. The chords of each workspace are in its file under the heading "Focus and keyboard".
- **Editing a chord.** Keyboard Shortcuts in Preferences (owned by the Preferences slice) lists every command with its chord per context; recording a chord sends `cmd:prefs.keymap_bind`. A conflict inside the same conflict domain is refused with the owner's error and the colliding command named in the row; a binding that shadows a drawing key is refused with the reason "Shadows a drawing key".
- **Browser profile.** No default chord uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab or F5; the Preferences list shows the reason beside any chord the browser reserves.
- **Discoverability.** Every menu row and toolbar button shows its chord at its right edge; the palette rows show the chord of the Command rows; `?` with the focus outside a field opens the palette on the Settings chip filtered to shortcuts.

### States of the shortcut list (in Preferences)

| State | Text |
|---|---|
| Empty filter | "N commands. Type to filter." |
| No match | "No command matches "<text>"." |
| Conflict | "<Chord> is already used by <command> in <context>. Choose another chord." |
| Browser-reserved | "<Chord> is reserved by the browser." |

## 4. Progress and cancellation

Behaviour is owned by REQ-UI-2204 and `dialogs-notifications-progress.md` section 4; this section fixes where it appears.

- **Where.** A job appears in three places that read the same `qry:job.list` and `qry:job.get`: the Jobs panel (`ui:panel.jobs`), the status bar (the oldest running job, with "and N more" when several), and the progress toast after 1000 ms (360 wide, 16 from the edge, 8 apart, at most 4 shown, `WS_JOBS_IN_FLIGHT_MAX` = 4 running).
- **Row.** Name of the job, a determinate bar with the percentage as text when the job reports a fraction, otherwise an indeterminate bar with elapsed seconds, and Cancel. Cancel sends `cmd:job.cancel` once and the row reads "Cancelling…" until the job ends; the end is "Cancelled" with the count of files or entities left changed (0 for a pure job).
- **Queued.** A fifth job waits as "Queued, position N" and has Cancel.
- **Reduced motion.** The bar steps without animation and the indeterminate bar becomes the elapsed-seconds text only.

### States of a job row

| State | Text |
|---|---|
| Running | "<Job name> 40 %" or "<Job name> 12 s" |
| Cancelling | "Cancelling…" |
| Cancelled | "Cancelled. No files changed." or "Cancelled. N files were already written." |
| Done | "Done in 4.2 s" with the result link where the job has one |
| Failed | "Failed: <code>" with Show details (opens the diagnostics record, section 5) and Retry where the job can be retried |

## 5. Diagnostics presentation

The records are those of `qry:diag.records` (REQ-UI-2205); the Log panel (`ui:panel.log`) and Diagnostics panel (`ui:panel.diagnostics`) are the surfaces.

- **Severity** is a word and a glyph ("Error", "Warning", "Info"), never colour alone. Rows are sorted newest first and filterable by severity, source workspace and text.
- **Links.** A record that names an entity has a link that selects it (`cmd:selection.set`) and activates its owning workspace (`cmd:workspace.activate`); a record that names a command shows the command id; a record with an error code shows the code and the owner's message.
- **Copy.** Copy record writes the record as text to the clipboard (a host effect of the shell, not a document command).
- **Level and clear.** `cmd:diag.set_level` sets the level and `cmd:diag.clear` clears the list after an inline "Clear N records?" confirmation row (not a dialog).

### States of the Log panel

| State | Text |
|---|---|
| Empty | "No messages. Problems and notices appear here." |
| Loading | "Loading messages…" |
| Filtered to nothing | "No messages match the filter." |
| Error | "Could not read the log: <code>" with Retry |

## 6. MCP activity in the shell

The MCP activity view (workspace `ui:ws.mcp_activity`) is the only place agent sessions are inspected. In every other workspace the status bar shows an agent indicator: the number of open agent sessions and "Agent changes pending" when an agent branch has unpromoted changes; activating it is `cmd:workspace.activate` for `ui:ws.mcp_activity`. The indicator reads `qry:agent.sessions` and is absent when the host offers no agent bridge.

## 7. Event to command mapping

| Event | Command or query | Undo |
|---|---|---|
| Ctrl+K, Ctrl+Shift+P, F1 (no tooltip target) | `cmd:ui.palette_open` | none |
| F1 (a tooltip target exists) | `cmd:ui.explain` | none |
| Typing in the palette, chip change | `qry:ui.palette_search` | none |
| Activate a Command row | the row's command | the command's |
| Activate a Panel row | `cmd:panel.open` | none |
| Activate an object row | `cmd:selection.set`, `cmd:workspace.activate` | none |
| Escape in the palette | `cmd:ui.palette_close` | none |
| Workspace tab, Alt+digit | `cmd:workspace.activate` | none |
| Reset layout | `cmd:workspace.reset_layout` | none |
| Record a chord | `cmd:prefs.keymap_bind` | one settings entry |
| Cancel a job | `cmd:job.cancel` | none |
| Job list | `qry:job.list`, `qry:job.get` | none |
| Diagnostics list | `qry:diag.records` | none |
| Clear diagnostics, set level | `cmd:diag.clear`, `cmd:diag.set_level` | none (diagnostic state) |
| Agent indicator | `qry:agent.sessions`, `cmd:workspace.activate` | none |

## 8. Accessibility

- The palette is a combobox with a listbox; the active row is announced with kind, label and path; the count line is a polite live region; the chips are a toolbar of toggle buttons with `aria-pressed`.
- Job rows are a list; progress is announced at most every 5 seconds and on completion; failures are assertive.
- Matched ranges use underline plus weight, never colour alone; severity uses words.
- Every control named here has an accessible name equal to its visible label and shows its chord.

## 9. Requirements and acceptance criteria

### REQ-UI-1150 — The palette chips send the query they show
- **Statement:** The kinds and scope sent by the palette equal the active chips, the prefixes set the chips, and the rows equal the query result in order.
- **Priority:** must

#### AC-UI-1150.1 — Chips and prefixes
- **Criterion:** For the 12 chip combinations of 4 queries, the `kinds` and `scope` sent equal the active chips in 48 of 48 cases; `#tree` sets only the Tags chip; the displayed rows equal `qry:ui.palette_search` in count and order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project of 5000 objects"), chip_combinations(12), queries(4)].
do := [for_each(Combination, type_and_read_rows(Combination)), type("#tree")].
expect := [kinds_scope_equal_chips == 48, rows_equal_query == true, prefix_hash_chips == ["Tag"]].
```

### REQ-UI-1151 — Activation does what the kind says
- **Statement:** Enter on a row sends exactly the command the row's kind names and closes the palette first.
- **Priority:** must

#### AC-UI-1151.1 — Activation
- **Criterion:** For one row of each of the 10 kinds, Enter sends the named commands in order (palette close first), Ctrl+Enter on an object row changes the active workspace without changing the selection of the current one, and the palette is closed in 10 of 10 cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with one result of each kind")].
do := [for_each(Kind, activate_first_row_of(Kind)), ctrl_enter_on_object_row()].
expect := [commands_sent_match_kind == 10, palette_closed_first == true, closed_after == 10, ctrl_enter_keeps_selection == true].
```

### REQ-UI-1152 — Palette states show their exact text
- **Statement:** The empty, loading, no-result and blocked states of the palette show the text of section 1.
- **Priority:** must

#### AC-UI-1152.1 — Text
- **Criterion:** The four states show exactly "Nothing searched yet. Type to search.", "Searching…", "No results for "zzzz". Try another word, or remove a chip." and "Close the dialog to search." in 4 of 4 cases, and the loading text appears only after 150 ms.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project"), slow_query_ms(400)].
do := [open_palette_empty(), type("a"), type("zzzz"), open_modal_then_press_ctrl_k()].
expect := [texts == ["Nothing searched yet. Type to search.", "Searching…", no_results_text("zzzz"), "Close the dialog to search."], loading_text_delay_ms == 150].
```

### REQ-UI-1153 — Switching a workspace keeps the work
- **Statement:** Activating a workspace changes the arrangement only: selection, tool, playhead, running jobs and unsaved edits are unchanged.
- **Priority:** must

#### AC-UI-1153.1 — Keeps state
- **Criterion:** After switching through all 18 workspaces and back by Alt+digit, Ctrl+Alt+Left and Ctrl+Alt+Right, the selection, active tool, playhead, running job count and document canonical encoding equal their values before, and no history entry was added.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with selection, running job and unsaved edits")].
do := [switch_through_all_workspaces(), switch_back()].
expect := [selection_equal == true, tool_equal == true, playhead_equal == true, running_jobs_equal == true, encoding_equal == true, history_entries_added == 0].
```

### REQ-UI-1154 — A chord never shadows a drawing key
- **Statement:** Recording a chord in a Workspace or Panel context that equals a `Canvas` drawing key is refused with the stated reason and changes nothing.
- **Priority:** must

#### AC-UI-1154.1 — Refusal
- **Criterion:** Binding the letter B in `Workspace:scene_composition` is refused with "Shadows a drawing key" and sends no changing envelope; binding Ctrl+Alt+Y there succeeds with 1 `prefs.keymap_bind` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("default keymap")].
do := [record_chord("Workspace:scene_composition", "B"), record_chord("Workspace:scene_composition", "Ctrl+Alt+Y")].
expect := [first_refusal_text == "Shadows a drawing key", changing_envelopes_first == 0, bind_envelopes_second == 1].
```

### REQ-UI-1155 — One job, three places, one cancel
- **Statement:** A job is shown with the same state in the Jobs panel, the status bar and the toast, and one Cancel sends one `cmd:job.cancel`.
- **Priority:** must

#### AC-UI-1155.1 — Consistency
- **Criterion:** For a running job at 40 %, the three surfaces show 40 % in 3 of 3 cases within 100 ms of each other; Cancel on any surface sends 1 `job.cancel` envelope, all three read "Cancelling…" and then "Cancelled. No files changed.", and the toast does not appear before 1000 ms.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("one running job at 40 percent")].
do := [read_surfaces(), press_cancel_on_toast(), read_surfaces()].
expect := [surfaces_agree == 3, cancel_envelopes == 1, texts_after == ["Cancelling…", "Cancelled. No files changed."], toast_delay_ms_at_least == 1000].
```

### REQ-UI-1156 — Diagnostics rows are the records
- **Statement:** The Log panel rows equal `qry:diag.records` with severity words and working links.
- **Priority:** must

#### AC-UI-1156.1 — Equality and links
- **Criterion:** For 100 records of the three severities the rows equal the query in count and order, each row has the severity word, and activating the entity link of 10 records selects the entity and activates its owning workspace in 10 of 10 cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("100 diagnostic records, 10 with entity links")].
do := [read_rows(), activate_links()].
expect := [rows_equal_query == true, severity_word_on_each == 100, links_work == 10].
```

### REQ-UI-1157 — Agent indicator
- **Statement:** The status bar shows the number of open agent sessions and the pending-changes text, and activating it opens the MCP activity workspace.
- **Priority:** should

#### AC-UI-1157.1 — Indicator
- **Criterion:** With 2 open sessions and one branch with unpromoted changes the indicator reads "2 agents, changes pending" and activating it sends only `cmd:workspace.activate`; with no bridge it is absent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("2 agent sessions, one branch with changes"), fixture("no agent bridge")].
do := [read_indicator(), activate_indicator(), read_indicator_without_bridge()].
expect := [text == "2 agents, changes pending", envelope_names == ["workspace.activate"], present_without_bridge == false].
```

### REQ-UI-1158 — Keyboard reach of the cross-workspace surfaces
- **Statement:** The palette, chips, workspace switcher, chord recording, job cancel and diagnostics filters are reachable without a pointer.
- **Priority:** must

#### AC-UI-1158.1 — Keyboard only
- **Criterion:** A keyboard-only script searches with a chip, activates a result, switches workspace, cancels a job and filters the log with zero pointer events and sends only the commands of section 7.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with running job and log"), keyboard_only(true)].
do := [search_with_chip_by_keyboard(), activate_by_keyboard(), switch_workspace_by_keyboard(), cancel_job_by_keyboard(), filter_log_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:ui.palette_open", "cmd:ui.palette_close", "cmd:selection.set", "cmd:workspace.activate", "cmd:job.cancel"]].
```

## 10. Test identifiers

### TEST-UI-1150 — Palette
- **Verifies:** AC-UI-1150.1, AC-UI-1151.1, AC-UI-1152.1
- **Method:** ui-interaction

### TEST-UI-1153 — Switching and keymap
- **Verifies:** AC-UI-1153.1, AC-UI-1154.1
- **Method:** integration and ui-interaction

### TEST-UI-1155 — Jobs, diagnostics, agent indicator and keyboard reach
- **Verifies:** AC-UI-1155.1, AC-UI-1156.1, AC-UI-1157.1, AC-UI-1158.1
- **Method:** ui-interaction
