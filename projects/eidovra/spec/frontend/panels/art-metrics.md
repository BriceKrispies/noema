# Art metrics

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-808 to REQ-UI-809 and REQ-UI-871. The metrics, their definitions and the
check that produces them are ART's (`rendering/art-direction/constraints-metrics.md`, `qry:artdir.report`,
`cmd:artdir.check_render`). The registry row `ui:panel.art_metrics` is in `application-shell/panel-registry.md` §1.

## Art metrics panel (`ui:panel.art_metrics`)

Shows the art-direction report of the active document: the constraint and metric rows that ART computes for the current
render, each with its target and pass or fail state. The panel displays ART's report and computes nothing of its own.

### Layout (px)

```
+-- Art metrics --------------------------------------------- [check render] --+ 24
| Metric                     Value      Target        State                     | 20
| Colours in use             14         <= 16         pass                      | 20
| Value bands per ramp       4          = 4           pass                      | 20
| Outline width              1 px       = 1 px        pass                      | 20
| Hue drift (family)         6.2 deg    <= 4 deg      fail                      | 20
+-------------------------------------------------------------------------------+
| 3 of 4 pass · report of render 12 at 512 × 512                               | 20
+-------------------------------------------------------------------------------+
```

- Rows 20 px high; the state column shows the word, never colour alone.

### Data source

- `qry:artdir.report` for every row, its value, target and state, and the render identity in the footer.

### Controls

| Control | Command |
|---|---|
| Check render | `cmd:artdir.check_render` with `scope` and the `render_hash` of the shown render at zoom 1 (asks ART to compute the report for it); the two-step rule below applies |
| Row click | Panel-local focus; shows the constraint's explanation from the report |

Check render has two steps (`rendering/art-direction/commands-artdir.md`, `cmd:artdir.check_render`). The first issue returns a `CanonicalRender` job when the buffer of the hash is not stored; when that job completes, the panel issues `cmd:artdir.check_render` again, once, with the same payload, and the second issue returns the `ArtConstraintCheck` job. When that job completes the panel reads `qry:artdir.report` again and shows the rows. The reissue is made by the panel from the job completion, not by the user, and only for a job that this panel's own first issue started; a cancelled or failed job ends in the Not checked state with the refusal (`err:artdir.buffer_not_found`, `err:artdir.field_out_of_range` with path `zoom`, `err:artdir.buffer_too_large`) shown inline. Check render is disabled from the first issue until the second job completes. Any committed art direction command changes the render hash and returns the panel to Not checked.

### Selection

The focused row is panel-local focus. The panel writes no selection.

### States

| State | Text |
|---|---|
| No render yet | "No render to check. Render the view first." |
| Not checked | `qry:artdir.report` returned `err:artdir.report_not_found` for the render hash of the shown render. The panel shows the text "Not checked. Check render to measure this render." and the footer "not checked"; it shows no metric value, no target comparison and no pass or fail mark, and no row of a report stored for any other render hash. Check render is enabled. This is the normal state of an unchecked render, not an error, and the error text of `common.md` section 8 is not shown for it (`workspaces/art-direction.md` section 7.4) |
| Checking | A job of the two steps below is running: the text "Checking render {percent}%…", where `{percent}` is the percentage of the job (`JobState` progress, as the compile job of REQ-UI-426 shows), Check render disabled |
| Report stale | "The report is for an earlier render. Check render to update it." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Copy row (local action `CopyText` of the row text); Show constraint in the art direction panel (local action `OpenPanel(ArtDirection)`, `ui:panel.art_direction`).

### Keyboard

Listbox model; Enter shows the explanation of the focused row.

### Accessibility

Each row name reads the metric, value, target and state, for example "Hue drift, 6.2 degrees, target 4 degrees or less, fail".

### Native and browser

Identical.

### REQ-UI-808 — Rows from the report
- **Statement:** Every row is a row of `qry:artdir.report` with its value, target and state, in the report's order.
- **Priority:** must

#### AC-UI-808.1 — Order and values
- **Criterion:** For a report of four rows, the panel shows the four rows in report order with the same value, target and state text, and the footer reads "3 of 4 pass" when three rows pass, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, array(ui.artdir_report_row), holds(array.len(R) == 4) => holds(ui.panel_rows(R) == R)) & all(R, array(ui.artdir_report_row), holds(array.len(R) == 4 and ui.pass_count(R) == 3) => holds(ui.footer(R) == "3 of 4 pass")).
evidence := [universal, universal].
```

### REQ-UI-809 — Check sends one command
- **Statement:** Check render sends exactly one `cmd:artdir.check_render` and changes no other row.
- **Priority:** must

#### AC-UI-809.1 — One envelope
- **Criterion:** Pressing Check render once, for a hash whose canonical buffer is stored, sends exactly one `cmd:artdir.check_render` envelope; the reissue after a `CanonicalRender` job is covered by AC-UI-871.2.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [hash_with_stored_canonical_buffer()].
do := [press(check_render())].
expect := [check_render_envelopes == 1].
```

### REQ-UI-871 — Not checked is a state with no values
- **Statement:** A render hash with no stored report shows the Not checked state with no metric value and no mark, and Check render runs the two steps of `cmd:artdir.check_render`, the second issued by the panel when the `CanonicalRender` job completes.
- **Priority:** must

#### AC-UI-871.1 — Not checked display
- **Criterion:** With `qry:artdir.report` answering `err:artdir.report_not_found` for the shown hash while a report is stored for another hash, the panel shows zero metric rows, zero pass or fail marks, the footer "not checked", the text "Not checked. Check render to measure this render.", no error text, and Check render enabled, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [report_stored_for_other_hash(), no_report_for_shown_hash()].
do := [repeat(10, open_constraints_section())].
expect := [metric_rows_shown == 0, pass_fail_marks_shown == 0, footer_text == "not checked", section_text == "Not checked. Check render to measure this render.", error_text_shown == false, check_render_enabled == true, differences_over_10_runs == 0].
```

#### AC-UI-871.2 — Two issues, then the rows
- **Criterion:** For a hash whose buffer is not stored, pressing Check render once sends exactly 1 `cmd:artdir.check_render`; when the `CanonicalRender` job completes the panel sends exactly 1 more with the identical payload and no user input; when the `ArtConstraintCheck` job completes the panel shows the stored report rows; Check render is disabled between the first send and that completion, and a cancelled `CanonicalRender` job sends 0 further envelopes and returns to Not checked, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [hash_without_stored_buffer()].
do := [repeat(10, press(check_render()), complete_job("CanonicalRender"), complete_job("ArtConstraintCheck")), repeat(10, press(check_render()), cancel_job("CanonicalRender"))].
expect := [check_render_envelopes_first_send == 1, reissue_envelopes_on_canonical_completion == 1, reissue_payload_identical == true, rows_shown_on_constraint_completion == true, check_render_disabled_between_send_and_completion == true, envelopes_after_cancel == 0, state_after_cancel == "Not checked", differences_over_10_runs == 0].
```

### TEST-UI-808 — Report rows
- **Verifies:** AC-UI-808.1
- **Method:** unit

### TEST-UI-809 — Check envelope
- **Verifies:** AC-UI-809.1
- **Method:** ui-interaction

### TEST-UI-871 — Not checked and two-step check
- **Verifies:** AC-UI-871.1, AC-UI-871.2
- **Method:** ui-interaction
