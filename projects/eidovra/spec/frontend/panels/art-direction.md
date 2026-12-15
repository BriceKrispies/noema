# Art direction

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-420 to REQ-UI-424, REQ-UI-872 and REQ-UI-873. The art direction model (ART
`ArtDirection`, `ColorRamp`, `DitherPattern`, `OutlinePolicy`, `ShadingBands`) and its `artdir.*` commands are ART's
(`rendering/art-direction/`); this panel edits the project art direction and the document override (ADR-0401: a
document override is a full replacement).

## ui:panel.art_direction — Art direction

Shows the project's art direction as sections: palette and ramps, shading bands, dither, outline, projection and
pixels per metre, lights, atmosphere, constraints, and the golden-image regeneration. The "effective" column shows
the value in force (project or document override) from `qry:artdir.effective`.

### Layout (px)

```
+-- Art direction: Forest (project) ------------------------------ override: fox_sprite [x] ---+ 24
| v Palette and ramps                                                                         | 20
|   Palette   [ forest_32 v ]       Ramps (4)   [edit]        family ramp  [ forest ]          | 24
| v Shading                                                                                   | 20
|   Bands     [ 3 ]                 Light     dir (-0.5, 0.7, 0.5)   [edit]                    | 24
| v Dither / outline                                                                          | 20
|   Dither    [ bayer_4 v ]  strength [ 0.25 ]      Outline  [ dark 1 px v ]                  | 24
| v Projection                                                                                | 20
|   Projection [ dimetric 2:1 v ]    pixels per metre [ 16.0 ]                                 | 24
| v Golden images         [regenerate]   3 of 3 golden images match                                   | 24
+---------------------------------------------------------------------------------------------+
```

- Field rows 24 px; section headers 20 px; label column 120 px.
- The document override switch (header) is a toggle: on creates the override as a copy of the project value
  (`cmd:artdir.override_create`), off removes it (`cmd:artdir.override_remove`) after the confirmation of REQ-UI-422.

The twelve sections (DEF-UI-R1-342). Each has a header with its source label, in this order: 1 Palette, 2 Ramps,
3 Shading bands, 4 Dither, 5 Outline, 6 Projection, 7 Pixels per metre, 8 Lights, 9 Atmosphere, 10 Constraints, 11 Detail,
12 Golden images. The Layout above shows sections 1 to 6 and 12 expanded; sections 7 to 11 are collapsed rows with the same
header form ("> Lights   source: project"), and their fields are the ones the Controls table names for them.
Collapsed state is `PanelLocalState::collapsed`.

### Data source

- `qry:artdir.effective` (value in force, with its source tier), `qry:material.list` for the pattern names used by ramps.
- The golden line reads `qry:artdir.golden_status` (ART, `rendering/art-direction/commands-artdir.md`), which ART owns because ART stores the golden digests and their revision history (`rendering/art-direction/reference-golden.md`, `GoldenRevision`). Parameters: `{ document }`. Result: `Vec<GoldenStatus>`, one row per `GoldenKey` (scene, view, width), each row holding the key, the current golden digest, the digest of the stored canonical render of that view under the effective art direction (`None` when no such render is stored), and a state `Match` (digests equal), `Differs` (digests differ) or `NotRendered` (no stored render). Errors: `err:artdir.document_not_found`. The query compares stored digests only and renders nothing.
- The constraints section reads `qry:artdir.report` for the render hash of the shown reference render, and shows what `art-metrics.md` shows in its Not checked, Checking and Checked states (REQ-UI-872).
- `qry:artdir.report` is not read by the golden line: it returns one `ConstraintReport` for one render hash and carries no
  golden match count (`rendering/art-direction/commands-artdir.md`).

### Controls

| Control | Command |
|---|---|
| Palette drop-down | `cmd:artdir.set_palette` |
| Ramp edit | `cmd:artdir.ramp_update`; add, derive, remove: `cmd:artdir.ramp_create`, `cmd:artdir.ramp_derive`, `cmd:artdir.ramp_remove` |
| Family ramp | `cmd:artdir.set_family_ramp` |
| Shading bands | `cmd:artdir.set_shading` |
| Light | `cmd:artdir.set_light` |
| Dither | `cmd:artdir.set_dither` |
| Outline | `cmd:artdir.set_outline` |
| Projection | `cmd:artdir.set_projection` |
| Pixels per metre | `cmd:artdir.set_pixels_per_metre` (range `[1.0, 256.0]`, ADR-0423; ART default 16.0). The field pre-checks the draft against the range and sends nothing when it is out of range (`err:panel.invalid_number` in the tooltip); the command's own refusals are ART's `err:artdir.field_out_of_range` (path `pixels_per_metre`) and `err:artdir.non_finite` |
| Detail, atmosphere, constraints | `cmd:artdir.set_detail`, `cmd:artdir.set_atmosphere`, `cmd:artdir.set_constraints` |
| Check render (button of the Constraints section header) | `cmd:artdir.check_render` with `scope` and the `render_hash` of the shown reference render at zoom 1; two steps as in `workspaces/art-direction.md` section 7.4 and `art-metrics.md` |
| Pattern tunes (list in section 11, Detail: each pattern that has a tune in the document override, with "tuned" next to its name) | Opens `ui:panel.pattern_editor` on that pattern with scope This document (`pattern-editor.md`, REQ-UI-873); the button `Use library pattern` on a tuned row sends `cmd:artdir.clear_pattern_tune { document, pattern }`, one envelope |
| Override switch | `cmd:artdir.override_create`, `cmd:artdir.override_remove` |
| Regenerate (one golden row) | `cmd:artdir.golden_regenerate` `{ scene, view, reason }` for that row's key, with the reason typed in the field beside it; one envelope per row |

Every committed field is one envelope (`common.md` §4.3). A change that alters rendered output sends the change
only; the golden regeneration is a separate explicit command, never automatic.

The Constraints section follows the not-checked rule of `workspaces/art-direction.md` section 7.4. When `qry:artdir.report` answers `err:artdir.report_not_found` for the shown render hash, the section shows "Not checked", no metric value, no pass or fail mark and no bound comparison, never a report stored for another hash, and offers Check render. Pressing Check render sends one `cmd:artdir.check_render`; when the `CanonicalRender` job it returns completes, the panel sends the same command once more with the same payload, and the `ArtConstraintCheck` job that returns completes into the stored report. The button is disabled while either job runs. The command has no undo and changes no authored value. Any committed art direction command changes the render hash and returns the section to Not checked.

### Selection

Art direction is a single document-level value; there is no selection. The override switch is the scope.

### States

| State | Text |
|---|---|
| No project | "No project is open." |
| Override on | Header shows the override name and the switch; sections show the override values |
| Golden mismatch | Below the golden line: "D of M golden images differ. Regenerate to accept the new output." with D the number of `Differs` rows (REQ-UI-424) |
| Golden status unavailable | `qry:artdir.golden_status` answered an error: the golden line reads "Golden status unavailable" with the error code, no count is shown, and the Regenerate rows stay hidden |
| Constraints not checked | "Not checked. Check render to measure this render." with no value and no mark (REQ-UI-872) |
| Loading, error | As `common.md` §2, §8 |

**Text table: ui:control.art_direction.golden.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `golden_status_unavailable(State)` | `"Golden status unavailable: {code}"` | `-` | `REQ-UI-424` |
| 2 | `true` | `"{matched} of {total} golden images match"` | `-` | `REQ-UI-424` |

This table defines the golden line, the control `ui:control.art_direction.golden`. `golden_status_unavailable(State)` holds when `qry:artdir.golden_status` answered an error, and the line then carries that error's code. `{matched}` is the number of `Match` rows and `{total}` the number of rows of that answer, so zero rows give "0 of 0". The line keeps the literal plural "golden images": a template that pluralises "match" as well as the noun needs a verb-aware form, which this line does not use. The line never reads `qry:artdir.report` (REQ-UI-424).

**Text table: ui:control.art_direction.mismatch.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `golden_mismatch(State)` | `"{differs} of {total} golden images differ. Regenerate to accept the new output."` | `-` | `REQ-UI-424` |
| 2 | `true` | `""` | `-` | `REQ-UI-424` |

This table defines the mismatch line, the control `ui:control.art_direction.mismatch`, shown below the golden line. `golden_mismatch(State)` holds when `qry:artdir.golden_status` answered at least one `Differs` row; `{differs}` is the number of those rows and `{total}` the number of rows of that answer. The empty template of row 2 is the empty text, so the line is omitted.

### Context menu

Reset section to project value (override only; the section's own set command of the Controls table with the project value, one envelope); Copy section (local action `CopyText` of the section's effective value as canonical JSON); Regenerate golden (on a golden row: `cmd:artdir.golden_regenerate` for that row's key, as the Controls table).

### Keyboard

Tab order of sections top to bottom; Enter opens inline edits; Up and Down change numeric fields by their step.

### Accessibility

Sections are `group` roles; the override switch is a toggle named "Document override, on" or "off".

### Native and browser

Identical.

### REQ-UI-420 — Effective value shown
- **Statement:** Each section shows the value of `qry:artdir.effective` and labels its source as "project" or "override".
- **Priority:** must

#### AC-UI-420.1 — Source label
- **Criterion:** With an override on, every section shows "override"; with it off, "project"; zero mismatches across 12 sections.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, bool, all(S, ui.artdir_section, holds(ui.source_label(S, O) == (O -> "override" ; "project")))).
evidence := exhaustive.
```

### REQ-UI-421 — Pixels per metre range
- **Statement:** Pixels per metre accepts the finite values in `[1.0, 256.0]` (ADR-0423, ART's range) and refuses every other value without an envelope.
- **Priority:** must

#### AC-UI-421.1 — Boundary
- **Criterion:** 0.5, 0, −1, 256.5 and NaN send zero envelopes and show `err:panel.invalid_number` in the field tooltip; 1.0 and 256.0 each send one `cmd:artdir.set_pixels_per_metre`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pixels_per_metre_field()].
do := [type("0.5"), commit(), type("0"), commit(), type("-1"), commit(), type("256.5"), commit(), type("NaN"), commit(), type("1.0"), commit(), type("256.0"), commit()].
expect := [envelopes_for_rejected_values == 0, rejected_tooltip == Err("panel.invalid_number"), set_pixels_per_metre_envelopes == 2].
```

### REQ-UI-422 — Override switch
- **Statement:** The override switch on creates the override as a copy of the project value, one envelope; off asks for confirmation (the override values are discarded, DEF-UI-R1-341) and then removes it, one envelope.
- **Priority:** must

#### AC-UI-422.1 — Copy on create
- **Criterion:** Switching on sends one `override_create`; the created override equals the project value field by field, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_values(), override_off()].
do := [switch_override_on()].
expect := [override_create_envelopes == 1, created_override_fields_equal_project_fields == true].
```

#### AC-UI-422.2 — Confirmed removal
- **Criterion:** Switching the override off opens the dialog "Remove the override of document fox_sprite? Its 12 override values are discarded and the project values apply again. A new override starts as a copy of the project values." with Cancel and Remove. Cancel sends zero envelopes; Remove sends one `cmd:artdir.override_remove` with `document` set to that document.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [override_on("fox_sprite", 12)].
do := [switch_override_off(), click(cancel), switch_override_off(), click(remove)].
expect := [dialog_text == "Remove the override of document fox_sprite? Its 12 override values are discarded and the project values apply again. A new override starts as a copy of the project values.", envelopes_after_cancel == 0, override_remove_envelopes == 1, override_remove_document == "fox_sprite"].
```

### REQ-UI-423 — Golden regeneration is explicit
- **Statement:** No golden image is regenerated except by the regenerate command, and changes to other fields send none.
- **Priority:** must

#### AC-UI-423.1 — No implicit regeneration
- **Criterion:** After 30 field edits, zero `artdir.golden_regenerate` envelopes have been sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [field_editable_section(), golden_images_stored()].
do := [repeat(30, field_edit())].
expect := [golden_regenerate_envelopes == 0].
```

### REQ-UI-424 — Golden summary
- **Statement:** The golden line always reads "N of M golden images match", read from `qry:artdir.golden_status` (parameter `document: Id<Document>`, result `Vec<GoldenStatus>` with states `Match`, `Differs` and `NotRendered`): N is the number of `Match` rows and M the number of rows, so a `NotRendered` row and a `Differs` row both count as not matching. When D ≥ 1 rows are `Differs`, the mismatch text of the States table is shown below it. It never reads `qry:artdir.report` for it.
- **Priority:** must

#### AC-UI-424.1 — Summary text
- **Criterion:** For rows (Match, Match, Match) the line reads "3 of 3 golden images match" and no mismatch text is shown; for (Match, Differs, Differs) it reads "1 of 3 golden images match" with the mismatch text "2 of 3 golden images differ. Regenerate to accept the new output."; for (Match, NotRendered) it reads "1 of 2 golden images match" and no mismatch text; for zero rows it reads "0 of 0 golden images match"; a scripted run of 10 golden-line frames sends zero `artdir.report` queries.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [golden_status(rows(Match(), Match(), Match())), golden_status(rows(Match(), Differs(), Differs())), golden_status(rows(Match(), NotRendered())), golden_status(rows())].
do := [observe_summary_line(each_status), repeat(10, golden_line_frame())].
expect := [summary_text(rows(Match(), Match(), Match())) == "3 of 3 golden images match", mismatch_text_shown(rows(Match(), Match(), Match())) == false, summary_text(rows(Match(), Differs(), Differs())) == "1 of 3 golden images match", mismatch_text(rows(Match(), Differs(), Differs())) == "2 of 3 golden images differ. Regenerate to accept the new output.", summary_text(rows(Match(), NotRendered())) == "1 of 2 golden images match", mismatch_text_shown(rows(Match(), NotRendered())) == false, summary_text(rows()) == "0 of 0 golden images match", artdir_report_queries_in_10_frames == 0].
```

### REQ-UI-872 — Constraints not checked and Check render
- **Statement:** The Constraints section shows the not-checked state when `qry:artdir.report` returns `err:artdir.report_not_found` for the shown render hash, offers Check render, and reissues `cmd:artdir.check_render` once when the `CanonicalRender` job completes.
- **Priority:** must

#### AC-UI-872.1 — Not checked, then two issues
- **Criterion:** With no stored report for the shown hash and a stored report for another hash, the section shows "Not checked", zero metric values and zero marks; pressing Check render sends exactly 1 `cmd:artdir.check_render`, the completion of the `CanonicalRender` job makes the panel send exactly 1 more with the identical payload, the button is disabled in between, and after the `ArtConstraintCheck` job the section shows the stored rows, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [report_stored_for_other_hash(), no_report_for_shown_hash()].
do := [repeat(10, press(check_render()), complete_job("CanonicalRender"), complete_job("ArtConstraintCheck"))].
expect := [section_state_before_check == "Not checked", metric_values_shown == 0, marks_shown == 0, check_render_envelopes_after_press == 1, reissued_envelopes_after_canonical_render == 1, reissued_payload_identical == true, button_disabled_between_send_and_completion == true, stored_rows_shown_after_constraint_check == true, differences_over_10_runs == 0].
```

### TEST-UI-420 — Source labels
- **Verifies:** AC-UI-420.1
- **Method:** unit

### TEST-UI-421 — Pixels per metre
- **Verifies:** AC-UI-421.1
- **Method:** ui-interaction

### TEST-UI-422 — Override switch
- **Verifies:** AC-UI-422.1, AC-UI-422.2
- **Method:** integration

### TEST-UI-423 — No implicit regeneration
- **Verifies:** AC-UI-423.1
- **Method:** ui-interaction

### TEST-UI-424 — Golden summary
- **Verifies:** AC-UI-424.1
- **Method:** ui-interaction

### TEST-UI-872 — Constraints check
- **Verifies:** AC-UI-872.1
- **Method:** ui-interaction
