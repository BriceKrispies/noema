# Tabbed documents and fullscreen modes

Owner: UI. Requirements `REQ-UI-040` to `REQ-UI-044`. Document lifecycle commands belong to PER (`cmd:document.*`,
`cmd:project.*`); the shell owns the tab presentation, the close confirmation and the fullscreen state.

## 1. Document tabs

- Each open document is one `TabRef::Document` tab in a tab group of the active workspace (docking.md §3). Its tab title is the
  document's name, followed by `•` when it has unsaved changes. The tooltip shows the document's project-relative path.
- The open-document list is session state owned by PER and ARCH (`SessionState`). The shell never stores the list; it reads it
  through `qry:document.list` (PER) and reconciles its tabs with `reconcile_documents` (docking.md §3.1) in the view model.
- Opening a document (PER `cmd:document.open` or `cmd:document.create`) adds a tab to the active document group, or to the group that held the last active
  document. Its tab becomes active and `FocusRegion::Document(id)` is set.
- The active document is `SessionState.active_document`, owned by ARCH. The shell never writes it directly. The one command that sets it is
  PER's `cmd:document.activate { document }` (persistence/commands-document-activate-revert.md, ADR-0022 item 4); `cmd:document.open`,
  `cmd:document.create` and `cmd:document.close` are not relied on to set it. Every user action that changes the active tab is therefore the
  same ordered list of commands: (1) `cmd:document.activate { document }`, (2) `cmd:workspace.select_tab` for the tab (a layout change that
  sets `TabGroup::active` only), (3) `cmd:ui.focus_set { region: Document(id), via }` (focus; `via` is `Pointer` for a tab click and `Keyboard` for the next and previous document chords and for the other actions). The actions that issue it are a tab click, the
  next and previous document chords, the first tab after `cmd:document.open` or `cmd:document.create` (when `active_document` is not already
  that document), and the tab chosen by the closing rule of §2 after the active document closes (the closing command leaves
  `active_document` as ARCH rule S1 requires, and the shell then issues the list above for the chosen tab). With no open documents no list is issued.
- A document tab's middle click or `×` issues the close flow of §3.
- Keyboard: the native profile binds `Mod+Tab` and `Mod+Shift+Tab` to the next and previous document; the browser profile binds
  `Mod+Alt+Right` and `Mod+Alt+Left` to the same commands (menus-predicates.md §4, ADR-0903).

## 2. Documents and the active sprite

The viewport and the panels show the active document. When the active document is closed, the shell activates the document tab to the
right in the same group, else to the left, else the first document in tree order; with no open documents the Document region is empty
and the viewport shows the empty state defined by `viewport/`.

## 3. Closing a document

### 3.1 Flow

1. The close is requested by a tab, `cmd:document.close` from a menu row, or the palette.
2. The shell reads the `dirty` field of `qry:document.head` (PER) and submits `cmd:document.close { document, confirmed: false }`. If PER returns
   `err:document.unsaved_changes`, the shell opens the `Confirm` modal (dialogs-notifications-progress.md §1.4) with title `Close “<name>”?`,
   body `This document has unsaved changes.`, and the buttons `Save` (default), `Discard` (destructive), `Cancel`.
3. `Save` submits `cmd:project.save` for the project of the document (PER saves its dirty documents), then re-submits
   `cmd:document.close { document, confirmed: false }`. `Discard` submits `cmd:document.close { document, confirmed: true }` only after the
   confirmation, because `confirmed: true` is the only way PER discards unsaved work (ADR-0869; `cmd:document.close` has no `force`
   field, persistence/commands-project-document.md). `Cancel` leaves the document open. The shell has no other close path: no close
   with `confirmed: true` without this confirmation. The same rule holds for `cmd:project.close`, which takes `confirmed` and no `force`.
4. The tab is removed when PER's close succeeds. The focus rule of docking.md §9.1 applies.

### 3.2 State diagram

```
Open --close requested, clean--> Closing --PER ok--> Closed
Open --close requested, dirty--> Confirming --Save then close ok--> Closed
Confirming --Discard--> Closing --> Closed
Confirming --Cancel--> Open
Closing --PER error other than unsaved--> Open (notification Error with the error message)
```

The state is not stored in `UiState`; it is the pair (modal stack, PER state), so replay of the command log reproduces it.

### 3.3 Edge cases

- Closing the last document while the project is dirty for other reasons does not prompt for the project: project changes are handled by
  `cmd:app.quit` only.
- A document closed while a job for it is running: PER cancels the job (`cmd:job.cancel`) as part of its close; the shell only shows the
  resulting notifications.
- Two close requests for the same document while its confirmation is open: the second is ignored.

### 3.4 Revert to saved

`File > Revert to saved` (`ui:menu.file.revert`) runs PER's `cmd:document.revert { document, confirmed }` (persistence/commands-document-activate-revert.md), which resets the
head of the active document to its saved head and keeps the document open (ADR-0022 item 5, closed by DEF-PER-R7-921). The row is enabled by `document_dirty`.

1. The shell submits `cmd:document.revert { document, confirmed: false }`. PER returns `err:store.confirmation_required`, and the shell opens the `Confirm` modal
   (dialogs-notifications-progress.md §1.4) with title `Revert “<name>”?`, body `This discards the unsaved changes of this document. This cannot be undone.`
   and the buttons `Revert` (destructive, never the default) and `Cancel` (default).
2. `Revert` submits `cmd:document.revert { document, confirmed: true }`; `Cancel`, `Escape` and the backdrop close the modal and submit nothing.
3. `err:document.not_dirty` (the head already equals the saved head) and `err:document.in_use` are shown as `Error` notifications with the error message (command-palette.md §6). An agent is refused by SEC (`HistoryRewrite` and `DestructiveConfirm`); the shell offers the row to the human actor only.
4. The shell issues no activation, tab selection or focus command: the document stays open and active.

### 3.5 Close all

`File > Close all` (`ui:menu.file.close_all`, enabled by `document_open`) runs ASE's `cmd:sprite.close_all` (editor/pixel-editor/parity-gaps/file-commands.md §4), which decides every refusal for the whole set before any document closes (ADR-1643 item 5). pixel editor asks per document and stops at the first Cancel; Eidovra asks once.

1. The shell submits `cmd:sprite.close_all { confirmed: false }`. If it returns `err:document.unsaved_changes`, the shell opens `ui:modal.close_all`, a `Confirm` modal (dialogs-notifications-progress.md §1.4) with title `Close all documents?`, body `These documents have unsaved changes.` followed by the name of each dirty document once, in tab order, and the buttons `Discard and close all` (`ui:modal.close_all.discard`, destructive, never the default) and `Cancel` (`ui:modal.close_all.cancel`, default).
2. `Discard and close all` submits `cmd:sprite.close_all { confirmed: true }`; `Cancel`, `Escape` and the backdrop close the modal and submit nothing. To keep the work, the user cancels and saves first (`cmd:project.save` saves every dirty document of the project).
3. `err:sprite.no_open_documents` and `err:document.in_use` are shown as `Error` notifications with the error message (command-palette.md §6).

| ID | Control | Effect |
|---|---|---|
| `ui:modal.close_all` | The modal; focus order: `Discard and close all`, `Cancel`; one line per dirty document, in tab order | closing it with `Escape` or a click on the backdrop is the same as Cancel |
| `ui:modal.close_all.discard` | Button `Discard and close all`, destructive, never the default | `cmd:sprite.close_all { confirmed: true }` |
| `ui:modal.close_all.cancel` | Button `Cancel`, default | closes the modal and submits nothing |
[checks: AC-ASE-932.9]

## 4. Fullscreen

### 4.1 Modes

`FullscreenMode` (types.md §1): `Off`, `Canvas`, `Window`.

| Mode | Hides | Shows | Host effect |
|---|---|---|---|
| `Off` | nothing | all chrome | none |
| `Canvas` | menu bar, all dock panels except the Document region, status bar | tool strip, context bar, the Document region filling the dock area | none (in-workspace) |
| `Window` | nothing | all chrome | native: window fullscreen through the window API; browser: `requestFullscreen` on the document element |

The modes are exclusive: one `FullscreenMode` value holds one of them. A user who wants the canvas without window fullscreen uses `Canvas`
alone.

### 4.2 Transitions

The input table. Each input is a key or a command; `cmd:ui.fullscreen_set { mode }` sets the mode directly and is the MCP and CLI form.

| Mode before | `F11` | `Mod+Shift+F` | `Escape` (ADR-0957; focus-and-keyboard.md §6) | Host exit (browser or OS leaves window fullscreen) |
|---|---|---|---|---|
| `Off` | `Window` | `Canvas` | `Off` | `Off` |
| `Canvas` | `Window` | `Off` | `Off` | `Canvas` |
| `Window` | `Off` | `Canvas` | `Window` | `Off` |

- `F11` toggles window fullscreen: `Window` returns to `Off`, any other mode becomes `Window`.
- `Mod+Shift+F` toggles canvas fullscreen: `Canvas` returns to `Off`, any other mode becomes `Canvas`; a `Window` leaves the host fullscreen
  because the mode is no longer `Window`.
- `Escape` leaves `Canvas` only when no higher item of focus-and-keyboard.md §6 applies. It never changes `Window` (the browser consumes `Escape`
  to exit its own fullscreen, and the shell never binds `Escape` to a command while the browser is in fullscreen, ADR-0903 §9.3).
- A host exit is observed by the boundary (the `fullscreenchange` event or the window event) and submitted as `cmd:ui.fullscreen_set { mode: Off }`
  when the mode is `Window`; in `Canvas` or `Off` the host exit changes nothing.

### 4.3 Browser gesture rule

A browser `requestFullscreen` is refused without a user gesture. The boundary issues the request only from a key or pointer event whose
command is `cmd:ui.fullscreen_set(Window)`; a request from state alone (for example MCP) sets the state and the browser refuses the
request, which the shell reports as the notification `Fullscreen needs a click in the page. Use View › Full screen window to try again.` (level Warning) and leaves
`FullscreenMode::Window` set; the boundary retries on the next gesture.

### 4.4 Chrome in `Canvas`

The Document region is the whole dock area; floating windows are hidden in `Canvas` and reappear when the mode returns to `Off`. Modal
dialogs, the palette and notifications still show. The tool strip keeps its tool keys.

## 5. Requirements

### REQ-UI-040 — Document tabs equal the open documents

- **Statement:** Each open document has exactly one document tab, the tab title shows the dirty marker of §1, and the active document is the one `SessionState` reports.
- **Priority:** must

#### AC-UI-040.1 — Tab set and marker

- **Criterion:** For 500 generated states of 1 to 6 open documents with random dirty flags, the document tabs match the open set with 0 differences, and each title ends with `•` exactly when the document is dirty.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, document_state, holds(ui.document_tabs_as_set(S) == ui.open_set(S) and array.all(ui.open_documents(S), D => str.ends_with(ui.tab_title(D, S), "•") == ui.is_dirty(D, S)))).
evidence := sampled(gen.DocumentState(6), 500).
```

#### AC-UI-040.2 — Active tab follows session

- **Criterion:** After 200 random activate, open and close sequences, the active tab's document equals `SessionState.active_document` after every user action (the point at which all commands of the list of §1 have been applied; the intermediate states between those commands are not steps), with 0 differences, and with no open document `SessionState.active_document` is `None` and the Document region shows the empty state.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [random_sequences(200, [activate(), open(), close()])].
expect := [active_tab_document_equals_session_active_document == true, differences == 0, (open_document_count == 0 -> active_document == None() and document_region == empty_state ; true)].
```

### REQ-UI-041 — Closing a dirty document asks first

- **Statement:** Closing a dirty document opens the three-choice confirmation of §3.1 and never closes it without a choice.
- **Priority:** must

#### AC-UI-041.1 — No silent loss

- **Criterion:** For every close path of §3.1 (tab, menu, palette, `Mod+Alt+W`) on a dirty document, the document is removed only after `Save` or `Discard`, in 100 % of 80 scripted runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dirty_document()].
do := [scripted_runs(80, close_each_path([close_tab(), close_menu(), close_palette(), key("Mod+Alt+W")]))].
expect := [removed_only_after_save_or_discard == true, runs_passing_share == 100].
```

#### AC-UI-041.2 — Focus after close

- **Criterion:** After a document close, the activated tab is the right neighbour in its group, else the left neighbour, else the first document in tree order, for 300 random layouts, with 0 exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_close_case, holds(ui.activated_after_close(C) == (ui.has_right_neighbour(C) -> ui.right_neighbour(C) ; ui.has_left_neighbour(C) -> ui.left_neighbour(C) ; ui.first_document_in_tree_order(C)))).
evidence := sampled(gen.DocumentCloseCase, 300).
```

### REQ-UI-042 — Fullscreen modes and transitions

- **Statement:** `FullscreenMode` has the three values of §4.1 and changes only by the transitions of §4.2.
- **Priority:** must

#### AC-UI-042.1 — Transition table

- **Criterion:** Every cell of the 3 × 4 input table of §4.2 yields the listed mode, in 12 of 12 cells, and every host exit that happens while the mode is not `Window` leaves the mode unchanged, with 0 exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.fullscreen_after(Off(), F11()) == Window() and ui.fullscreen_after(Off(), ModShiftF()) == Canvas() and ui.fullscreen_after(Off(), Escape()) == Off() and ui.fullscreen_after(Off(), HostExit()) == Off() and ui.fullscreen_after(Canvas(), F11()) == Window() and ui.fullscreen_after(Canvas(), ModShiftF()) == Off() and ui.fullscreen_after(Canvas(), Escape()) == Off() and ui.fullscreen_after(Canvas(), HostExit()) == Canvas() and ui.fullscreen_after(Window(), F11()) == Off() and ui.fullscreen_after(Window(), ModShiftF()) == Canvas() and ui.fullscreen_after(Window(), Escape()) == Window() and ui.fullscreen_after(Window(), HostExit()) == Off()).
evidence := concrete.
```

### REQ-UI-043 — Canvas mode hides exactly the listed chrome

- **Statement:** In `Canvas`, the chrome listed as hidden in §4.1 is not drawn and the Document region fills the dock area.
- **Priority:** must

#### AC-UI-043.1 — Hidden set and filled area

- **Criterion:** In `Canvas` at 3 window sizes, the drawn regions are exactly the tool strip, the context bar (when it has content) and the Document region, and the Document region equals the dock area in points, with 0 differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [mode(Canvas()), window_sizes(3)].
do := [render_frame()].
golden := expected_regions(tool_strip(), context_bar_when_content(), document_region(), dock_area()).
tolerance := exact.
expect := [drawn_regions == [tool_strip(), context_bar_when_content(), document_region()], document_region_points == dock_area_points].
```

### REQ-UI-044 — Window fullscreen follows the host

- **Statement:** The host window or page is fullscreen exactly when `FullscreenMode` is `Window`, and a host-side fullscreen exit is reported back as `cmd:ui.fullscreen_set(Off)`.
- **Priority:** must

#### AC-UI-044.1 — Two-way sync

- **Criterion:** In 100 scripted host events (OS fullscreen exit, browser `fullscreenchange`, MCP state change), the mode and the host's fullscreen state agree after each event, with 0 disagreements.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_host_events(100, [os_fullscreen_exit(), browser_fullscreenchange(), mcp_state_change()])].
do := [replay_host_events()].
expect := [disagreements_after_each_event == 0].
```
