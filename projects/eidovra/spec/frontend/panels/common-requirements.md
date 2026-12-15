# Panels: shared requirements

Owner: UI (`frontend/panels/`). Companion of `common.md` (sections 1 to 11 define the shared model; this file states the requirements, tests and invariants that verify it). Identifiers defined here are unchanged.

## 12. Cross-cutting requirements

Test strategy (ADR-0015): the panel view functions and the local-state rules are emitted from Noema definitions, so their
verification is agreement: for each scripted input in an AC below, the emitted Rust and Noema's reference machine produce
the same view model, selection set or state, and the ACs name the expected values. The egui rendering of a view model is
checked by the golden-image and ui-interaction ACs. No test in this file measures a GPU or CPU output (ADR-0016 applies to
the canonical renders, not to panel chrome).

Scope (DEF-UI-R7-563). Every requirement of this section applies to every value of `PanelKind::ALL` (`common.md` §1: 64 kinds, the
30 panels of the first table of `index.md` §7 and the 34 of its second table, `agent-sessions.md` to `terrain.md`). Each test below is a
parametrised run over `PanelKind::ALL`, so a panel added to the enum is covered the moment it is added, and no AC names a subset of
the panels. A second-table file states only what is specific to its panel; the conformance of, for example, `ui:panel.render_bindings` or
`ui:panel.lights` to the shared rules is established by TEST-UI-300 to TEST-UI-309 and TEST-UI-455 to TEST-UI-459 run for that kind.

### REQ-UI-300 — Panels are pure projections of AppState
- **Statement:** A panel's view model is computed from `AppState` (through queries) and `PanelLocalState`
  only; a panel stores no domain value across frames and mutates no `AppState` field.
- **Priority:** must

#### AC-UI-300.1 — No domain storage in panel code
- **Criterion:** The Noema kernel check of the view functions `view_*(&AppState) -> ViewModel` (rulings-r1 R1.2) accepts every panel definition as pure and total, with no effect and no state write, and the Rust regression check over the emitted view crate finds zero assignments to fields of `AppState`, `ProjectState`, `SessionState` or `Document`, and zero struct fields of type `Document`, `Asset`, `Node` or `Layer` in any view model type.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, ui.panel_definition, holds(ui.kernel_check_accepts(P)))
    & all(P, ui.panel_definition, holds(array.all(["AppState", "ProjectState", "SessionState", "Document"], Ty => (\+ ui.assigns_field_of_type(P, Ty)))))
    & all(M, ui.view_model_type, holds(array.all(["Document", "Asset", "Node", "Layer"], Ty => (\+ ui.has_field_of_type(M, Ty))))).
evidence := [static("Noema kernel check of the view functions"), static("Rust regression check over the emitted view crate"), static("Rust regression check over the emitted view crate")].
```

### REQ-UI-301 — Every write is one command envelope
- **Statement:** A user action that changes content sends exactly one `CommandEnvelope` (or one flat transaction) through the runtime.
- **Priority:** must

#### AC-UI-301.1 — One envelope per action
- **Criterion:** A scripted test of each control of each of the 64 `PanelKind::ALL` panels sends exactly one envelope per activation, observed at the runtime boundary, and zero envelopes for a view-only action.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel_kinds(64), each_control_of_each_panel()].
do := [for_each_control(activate()), for_each_control(view_only_action())].
expect := [envelopes_per_activation == 1, envelopes_for_view_only_action == 0].
```

### REQ-UI-302 — Queries are keyed by epoch
- **Statement:** A panel re-issues a query only when its parameters or `AppState::epoch` change.
- **Priority:** must

#### AC-UI-302.1 — No redundant query
- **Criterion:** With the epoch unchanged across 600 frames, the query counter of a panel stays at its initial value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.query_counter_after_unchanged_epoch(600) == ui.query_counter_initial()).
evidence := concrete.
```

### REQ-UI-303 — Panel metrics are the fixed values
- **Statement:** Panel chrome and rows use the metrics of §9.1.
- **Priority:** must

#### AC-UI-303.1 — Row height
- **Criterion:** In each list and tree panel, every rendered row's height is exactly 20 px at scale factor 1.0, and the header is exactly 24 px.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel_set("list_and_tree_panels"), scale_factor(1.0)].
golden := stored_golden_image(criterion("AC-UI-303.1")).
tolerance := exact.
expect := [array.all(rendered_rows, R => height_px(R) == 20), header_height_px == 24].
```

#### AC-UI-303.2 — Hit rectangle of a small marker
- **Criterion:** For a marker drawn 8 × 8 px centred at (100, 100), the hit rectangle is the half-open square x in [89, 111), y in [89, 111): a pointer at (89, 100) and (110, 100) hits it; (88, 100) and (111, 100) do not. For two markers centred at (100, 100) and (112, 100), the pointer at (105, 100) resolves to the first.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.marker_hit(ui.marker(100, 100, 8), 89, 100) and ui.marker_hit(ui.marker(100, 100, 8), 110, 100)
              and (\+ ui.marker_hit(ui.marker(100, 100, 8), 88, 100)) and (\+ ui.marker_hit(ui.marker(100, 100, 8), 111, 100))
              and ui.marker_at_pointer([ui.marker(100, 100, 8), ui.marker(112, 100, 8)], 105, 100) == Some(0)).
evidence := concrete.
```

### REQ-UI-304 — Five data states
- **Statement:** Each data region renders exactly one of the states of `PanelDataState`, with the empty text of its file. A boundary fact or the result of a host-answered query is read only from the named field of `HostSnapshot` (`_interfaces.md` C-28, C-30), never from `UiState`, a query or the host log, and a `HostRead::Refused(err:permission.denied)` is the Error state with no rows and no Retry button (AC-UI-304.3, AC-UI-304.4).
- **Priority:** must

#### AC-UI-304.1 — State coverage
- **Criterion:** For each panel, a test drives the query into Ready, Empty (each reason it defines), Loading and Error, and asserts the rendered region shows the matching text and nothing else.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel_kinds(all), query_states(ready(), empty_each_reason_it_defines(), loading(), error())].
do := [drive_query_into_each_state()].
expect := [rendered_text_matches_state == true, other_text_rendered == false].
```

#### AC-UI-304.2 — Panel-local error lines
- **Criterion:** Each of four scripted conditions shows the one error line of §8 and nothing else: a row deleted before the command is sent shows `err:panel.target_missing` and the panel re-reads; a query that fails without a specific display shows `err:panel.query_failed` with a Retry button; an empty `HostSnapshot.frame_timings.samples` shows `err:panel.no_samples` in `ui:panel.performance` with no Retry button; a target kind the panel does not support shows `Not applicable` and no `err:panel.unsupported_target` line (§10). Zero deviations over the four conditions.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.only_error_line_shown(target_deleted(), Err("panel.target_missing")) and ui.panel_rereads(target_deleted()) and ui.only_error_line_shown(query_failed(), Err("panel.query_failed")) and ui.retry_button_shown(query_failed()) and ui.only_error_line_shown(empty_samples("ui:panel.performance"), Err("panel.no_samples")) and ui.retry_button_shown(empty_samples("ui:panel.performance")) == false and ui.shown_text(unsupported_target()) == "Not applicable" and ui.error_line_shown(unsupported_target()) == false).
evidence := concrete.
```

#### AC-UI-304.3 — Value path
- **Criterion:** With a snapshot whose `agent_audit` is `Ok` with 3 sessions of 4 entries, the audit list of `ui:panel.mcp_operations` shows 12 rows, and static analysis finds zero calls of `qry:agent.audit`, `qry:agent.bridge` and zero reads of the host log in panel code.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.audit_row_count(ui.snapshot_agent_audit_ok(3, 4)) == 12) & holds(ui.panel_query_calls(["agent.audit", "agent.bridge"]) == 0 and ui.panel_host_log_reads() == 0).
evidence := [concrete, static("panel code of ui:panel.mcp_operations for calls of qry:agent.audit and qry:agent.bridge and reads of the host log")].
```

#### AC-UI-304.4 — Refusal case
- **Criterion:** With `agent_audit` set to `Refused(err:permission.denied)`, `ui:panel.mcp_operations` and `ui:panel.agent_changes` show the error line of §8 naming `err:permission.denied`, show zero audit rows, send zero envelopes, and show no Retry button; the rest of each panel (sessions, change list) is unchanged. With `NotRunning` both show the host-not-running text. Zero deviations over the <!--n:variants:HostRead-->3 variants of `HostRead`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, ui.host_read_variant,
        (holds(V == Refused()) => holds(ui.error_line_code(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V))) == "permission.denied"
              and ui.audit_row_count(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V))) == 0
              and ui.envelopes_sent(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V))) == 0
              and (\+ ui.retry_shown(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V))))
              and ui.rest_of_panel_unchanged(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V)))
              and ui.error_line_code(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V))) == "permission.denied"
              and ui.audit_row_count(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V))) == 0
              and ui.envelopes_sent(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V))) == 0
              and (\+ ui.retry_shown(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V))))
              and ui.rest_of_panel_unchanged(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V)))))
        & (holds(V == NotRunning()) => holds(ui.shown_text(ui.panel_view("ui:panel.mcp_operations", ui.snapshot_with_agent_audit(V))) == ui.host_not_running_text("ui:panel.mcp_operations")
              and ui.shown_text(ui.panel_view("ui:panel.agent_changes", ui.snapshot_with_agent_audit(V))) == ui.host_not_running_text("ui:panel.agent_changes")))).
evidence := exhaustive.
```

### REQ-UI-305 — Loading indicator delay
- **Statement:** The loading indicator appears only after `LOADING_SHOW_DELAY_MS = 150` ms of an unanswered query.
- **Priority:** must

#### AC-UI-305.1 — Tick-scripted delay
- **Criterion:** With `since` = 1 000 000 ms, a unit test that feeds scripted `last_tick` values to the Loading rule of §2 gives: an answer delivered at `last_tick` = 1 100 000 ms (100 ms) shows no indicator at any tick; with no answer, the indicator is absent at 1 000 050, 1 000 100 and 1 000 149 ms and present at exactly 1 000 150 ms and at every later tick. A tick value that repeats the same time changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, u64, holds(ui.loading_indicator(1000000, Some(1100000), T) == false))
    & holds(ui.loading_indicator(1000000, None(), 1000050) == false and ui.loading_indicator(1000000, None(), 1000100) == false and ui.loading_indicator(1000000, None(), 1000149) == false and ui.loading_indicator(1000000, None(), 1000150) == true)
    & all(T, u64, holds(T >= 1000150) => holds(ui.loading_indicator(1000000, None(), T) == true))
    & holds(ui.loading_after_ticks(1000000, None(), [1000100, 1000100]) == ui.loading_after_ticks(1000000, None(), [1000100])).
evidence := [universal, concrete, universal, concrete].
```

#### AC-UI-305.2 — Frame rate independence
- **Criterion:** Two runs of the same scripted tick sequence, one rendering 30 application frames between consecutive Ticks and one rendering 120, produce identical visible Loading states at each Tick; zero differing states.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ui.scripted_tick_sequence, holds(ui.loading_states_at_ticks(S, 30) == ui.loading_states_at_ticks(S, 120))).
evidence := universal.
```

### REQ-UI-306 — Context menu entries map to commands
- **Statement:** Every context menu entry with `command: Some(id)` names a command that exists in the command registry, and every entry's availability follows its file's rule.
- **Priority:** must

#### AC-UI-306.1 — Registry check
- **Criterion:** A build-time test resolves every `cmd:` named by a panel file's context menu against the generated registry and finds zero unresolved names.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, ui.context_menu_command_name, holds(ui.command_resolves_in_registry(C))).
evidence := static("panel files' context menus resolved against the generated command registry").
```

#### AC-UI-306.2 — Every entry is a command or a local action
- **Criterion:** For each of the 64 `PanelKind::ALL` panels, every `ContextMenuEntry` it can build has exactly one of `command` and `local` equal to `Some` (zero entries with both or neither), and its `LocalAction` is one of `ExpandAll`, `CollapseAll`, `ResetColumns`, `ResetPanel`, `ToggleShowSelectedOnly`, `ToggleShowReach`, `OpenPanel`, `CopyText`, `SetFilter`, `PasteText` (`common.md` §6). Activating a `CopyText` entry sends 0 envelopes, leaves `AppState` unchanged and returns exactly 1 `Effect::Clipboard(ClipboardRequest::WriteText(text))` whose text equals the displayed text the file names (for the recovery row "meadow_scene" the copied text is `meadow_scene`); activating an `OpenPanel` entry sends 0 envelopes and changes only the workspace layout of `UiState`; activating `PasteText` returns exactly 1 `Effect::Clipboard(ClipboardRequest::Read)` and sends no envelope until the draft is committed; every entry has `enabled` and, when disabled, a `disabled_reason`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel_kinds(64), context_menu_entries_of_each_panel(), recovery_row("meadow_scene")].
do := [for_each_panel(build_context_menu_entries()), activate(copy_text_entry()), activate(open_panel_entry()), activate(paste_text_entry())].
expect := [entries_with_exactly_one_of_command_or_local == true, local_actions_in_allowed_set == true, copy_text_envelopes == 0, copy_text_app_state_unchanged == true, copy_text_clipboard_effects == 1, copy_text_written == "meadow_scene", open_panel_envelopes == 0, open_panel_changes_only_layout == true, paste_clipboard_read_effects == 1, paste_envelopes_before_commit == 0, every_entry_has_enabled_and_reason_when_disabled == true].
```

### REQ-UI-307 — Panel state stays out of history
- **Statement:** Changes to `PanelLocalState` never create a history entry and never change the document.
- **Priority:** must

#### AC-UI-307.1 — Undo unaffected by view changes
- **Criterion:** After a sequence of 50 scroll, filter and collapse actions, the document revision equals the revision before the sequence and the undo cursor is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_revision_recorded(), undo_cursor_recorded()].
do := [repeat(50, one_of(scroll(), filter(), collapse()))].
expect := [revision_after == revision_before, undo_cursor_after == undo_cursor_before].
```

### REQ-UI-308 — Selection is the effective selection
- **Statement:** A row shows as selected if and only if its target is in `selection.items`, read through `qry:selection.get` (§5 rule 1). No panel keeps a selection of its own.
- **Priority:** must

#### AC-UI-308.1 — Selection mirrors the effective set
- **Criterion:** For 1 000 random sequences of selection changes applied through commands and view gestures, the set of rows drawn selected equals `selection.items` restricted to the panel's `SelectionTarget` kinds, with zero differences, and `PanelLocalState` holds no field that stores a domain target.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ui.selection_change_sequence, holds(ui.rows_drawn_selected(S) == ui.selection_items_restricted_to_panel_kinds(S))) & all(F, ui.panel_local_field, holds(ui.stores_domain_target(F) == false)).
evidence := [sampled(gen.SelectionChangeSequence, 1000), universal].
```

#### AC-UI-308.2 — Every selecting gesture goes through the session set
- **Criterion:** For each of the twenty one `SelectionTarget` kinds that a panel selects (§5 rule 4), a click, a Ctrl-click and a Shift-click on a row of that kind send exactly one `cmd:selection.set` with mode `Replace`, `Toggle` and `Range`, and the next `qry:selection.get` returns the changed `items`; the document revision is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [selection_target_kinds(21), revision_recorded()].
do := [for_each_kind(click(row()), ctrl_click(row()), shift_click(row())), selection_get()].
expect := [selection_set_envelopes_per_gesture == 1, mode_per_gesture == [Replace(), Toggle(), Range()], selection_get_items_changed == true, revision_unchanged == true].
```

### REQ-UI-309 — Virtualized rendering
- **Statement:** A list renders only the rows of its `ListWindow` (§9.2).
- **Priority:** must

#### AC-UI-309.1 — Bounded row count
- **Criterion:** For a list of 65 536 rows with a 400 px tall viewport, the number of row widgets built per frame is at most `400 / 20 + 2 * 8 = 36`.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-LIST-64K".
unit := "row_widget_per_frame".
threshold := at_most(36).
```

### REQ-UI-455 — Keyboard model
- **Statement:** Every panel implements the shared keys of §7, and no panel binds a key that §7 assigns to another meaning.
- **Priority:** must

#### AC-UI-455.1 — Key table conformance
- **Criterion:** A test sends each key of §7 to each panel kind and asserts the documented behaviour, with zero mismatches across the <!--n:variants:PanelKind-->114 panels of `PanelKind::ALL` × the 13 keys Tab, Shift+Tab, Ctrl+Tab, Escape, Shift+F10, Menu, F2, Delete, Enter, Up, Down, Home and End (832 cells; the eight rows of the §7 table, whose Shift+F10 and Menu share a row and whose Up, Down, Home and End share a row). A key a panel gives no role (for example F2 where the file defines no rename) is expected to change nothing and send no envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel_kinds(64), keys(["Tab", "Shift+Tab", "Ctrl+Tab", "Escape", "Shift+F10", "Menu", "F2", "Delete", "Enter", "Up", "Down", "Home", "End"])].
do := [for_each_panel(for_each_key(send_key()))].
expect := [cells == 832, mismatches == 0, keys_without_role_change_nothing == true, keys_without_role_envelopes == 0].
```

### REQ-UI-456 — Focus visibility
- **Statement:** The focused control shows a `FOCUS_RING_W = 2` px outline outside its bounds.
- **Priority:** must

#### AC-UI-456.1 — Focus ring
- **Criterion:** The golden image of each focused control shows a 2 px outline in the focus colour outside the control, with zero pixels of the outline inside the control's rectangle.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [focused_control_set("every_focusable_control")].
golden := stored_golden_image(criterion("AC-UI-456.1")).
tolerance := exact.
expect := [outline_width_px == 2, outline_colour == focus_colour, outline_pixels_inside_control_rectangle == 0].
```

### REQ-UI-457 — Native and browser parity
- **Statement:** Panel layout, metrics, commands and text are identical on native and in the browser.
- **Priority:** must

#### AC-UI-457.1 — Identical golden layouts
- **Criterion:** For each panel's reference state, the native and browser renders differ in text layout by zero pixels in the panel rectangle, with the font set of DS.
- **Verification:** golden-image
- **Class:** exact
- **Test:** ? Verification is golden-image, and the text compares native and browser renders with zero pixel difference in the panel rectangle, but names no golden reference (both renders are produced by the test) and no tolerance beyond zero. The text does not say which renders are the reference for 'each panel's reference state'. Readings: (a) the browser render is the golden of the native render for each panel's reference state (kind golden_image, golden = the native render, tolerance exact); (b) a pair comparison that is not a golden image. The owner must name the reference state set.

### REQ-UI-458 — Numeric fields commit once
- **Statement:** A numeric field sends one command per commit, and a drag-scrub sends one command on release.
- **Priority:** must

#### AC-UI-458.1 — One command per drag
- **Criterion:** A scripted drag of 120 frames followed by release sends exactly one envelope and leaves one history entry.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field(), drag_frames(120)].
do := [drag(frames(120)), release()].
expect := [envelopes_sent == 1, history_entries == 1].
```

### REQ-UI-459 — Limits of the shared model
- **Statement:** The limits of §3, §4.1, §4.3 and §9.3 are enforced and reported with the codes of §8.
- **Priority:** must

#### AC-UI-459.1 — Filter length
- **Criterion:** A 300-byte filter is truncated to 256 bytes at a character boundary, and the field shows `err:panel.text_too_long`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, str, holds(str.byte_len(F) == 300) => holds(ui.filter_after_input(F) == str.prefix_bytes(F, 256) and ui.field_error_after_input(F) == Err("panel.text_too_long"))).
evidence := universal.
```

## 13. Tests for this file

### TEST-UI-300 — Pure projection check
- **Verifies:** AC-UI-300.1
- **Method:** static-analysis (Noema kernel purity check of the view functions; archlint regression over the emitted view crate)

### TEST-UI-301 — One envelope per action
- **Verifies:** AC-UI-301.1
- **Method:** ui-interaction

### TEST-UI-302 — Epoch-keyed queries
- **Verifies:** AC-UI-302.1
- **Method:** unit

### TEST-UI-303 — Metrics golden
- **Verifies:** AC-UI-303.1, AC-UI-303.2
- **Method:** golden-image

### TEST-UI-304 — Data state coverage
- **Verifies:** AC-UI-304.1, AC-UI-304.2, AC-UI-304.3, AC-UI-304.4
- **Method:** ui-interaction

### TEST-UI-305 — Loading delay
- **Verifies:** AC-UI-305.1, AC-UI-305.2
- **Method:** ui-interaction

### TEST-UI-306 — Context menu registry and local actions
- **Verifies:** AC-UI-306.1, AC-UI-306.2
- **Method:** static-analysis (AC-UI-306.1) and ui-interaction (AC-UI-306.2)

### TEST-UI-307 — History unaffected by view
- **Verifies:** AC-UI-307.1
- **Method:** integration

### TEST-UI-308 — Selection mirror property
- **Verifies:** AC-UI-308.1, AC-UI-308.2
- **Method:** property

### TEST-UI-309 — Virtualization bound
- **Verifies:** AC-UI-309.1
- **Method:** perf-regression

### TEST-UI-455 — Keyboard table
- **Verifies:** AC-UI-455.1
- **Method:** ui-interaction

### TEST-UI-456 — Focus ring golden
- **Verifies:** AC-UI-456.1
- **Method:** golden-image

### TEST-UI-457 — Native and browser parity
- **Verifies:** AC-UI-457.1
- **Method:** golden-image

### TEST-UI-458 — Drag commits once
- **Verifies:** AC-UI-458.1
- **Method:** ui-interaction

### TEST-UI-459 — Shared limits
- **Verifies:** AC-UI-459.1
- **Method:** unit

### TEST-UI-465 — No domain state held by panels
- **Verifies:** INV-UI-300
- **Method:** static-analysis

### TEST-UI-466 — Selection is the session set only
- **Verifies:** INV-UI-301
- **Method:** property

## 14. Invariants

### INV-UI-300 — Panels hold no domain state
- **Statement:** No panel value outlives a frame in a form that contains a domain entity.
- **Verification:** static-analysis

```formal
statement := all(V, ui.panel_value, holds((ui.outlives_frame(V) and ui.holds_domain_entity(V)) == false)).
evidence := static("panel code of the frame loop").
```

### INV-UI-301 — Selection is the session set only
- **Statement:** The set of selected domain entities is exactly `SessionState::selection.items` of the caller and the document (rulings-r1 R10.1). No panel holds a second set, so no entity is ever in two sets.
- **Verification:** property

```formal
statement := all(S, ui.session_selection_state, holds(ui.selected_domain_entities(S) == ui.selection_items(S) and ui.panel_selection_set_count(S) == 0 and ui.entity_in_two_sets(S) == false)).
evidence := universal.
```

## 15. Decisions

- ADR-0960 (panels are pure projections; no panel commands) and ADR-0962 (field commit rules) are in
  `spec/decisions/`.
