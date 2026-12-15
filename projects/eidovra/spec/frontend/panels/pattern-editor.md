# Pattern editor

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-830, REQ-UI-831 and REQ-UI-873. A pattern is a procedural definition of ART, not a grid of cells:
`type:Pattern` holds a name, a `seed_key`, a `Polarity`, a `circumferential_period_m` and a `PatternKind` variant (`Stripes`, `Spots`, `Scales`, `Bark`,
`FoliageClusters`) with numeric parameters, whose ranges are in `rendering/art-direction/materials-patterns.md`. The commands are ART's
(`cmd:material.pattern_update` for the library entry, `cmd:artdir.set_pattern_tune` and `cmd:artdir.clear_pattern_tune` for one document,
`rendering/art-direction/pattern-tunes.md`; `qry:material.sample_pattern`). The registry row `ui:panel.pattern_editor` is in
`application-shell/panel-registry.md` §1.

## Pattern editor panel (`ui:panel.pattern_editor`)

Edits the parameters of the focused pattern and shows the pattern sampled on a grid. A scope control chooses what a parameter edit changes: the
library entry shared by every document (scope Library) or the active document only (scope This document).

### Layout (px)

```
+-- Pattern editor: bars (Stripes) ------- scope (o) Library ( ) This document ----+ 24
| axis [ U v ]   period_m [ 0.50 ]   duty [ 0.25 ]      Preview (tiled 3 x 3)      |
| polarity [ Dark v ]   circumferential period_m [ 1.00 ]   ##..##..##..           |
| seed_key [ bars ]                                          ##..##..##..           |
| Library value   tuned in this document: duty 0.55    [Use library pattern]       | 24
+-----------------------------------------------------------------------------------+
```

- Parameter rows 24 px; the preview is a 96 × 96 px sample grid.

### Data source

- The pattern of the document's library (`qry:material.list`) and, for scope This document, the tune of the document override (`qry:artdir.effective`, field `pattern_tunes`).
- `qry:material.sample_pattern` for the preview, so the editor shows the values of the canonical renderer (ADR-0428). The parameters are `origin: [0.0, 0.0]`, `width: 24`, `height: 24` and `step: [1 / ppm, 1 / ppm]` metres. `ppm` is the `pixels_per_metre` of the art direction in force for the scope of the preview, read through `qry:artdir.effective` with the same scope the preview query uses (`commands-material.md`, `qry:material.sample_pattern`, which samples at the `pixels_per_metre` of `effective_art_direction(state, document)`):
  - scope Library: `qry:artdir.effective { scope: Project }`, the project value; the preview sends no `document`;
  - scope This document: `qry:artdir.effective { scope: Document(d) }` for the active document `d`, which returns the document override's `pixels_per_metre` when the override sets one and the project value otherwise; the preview sends `document: Some(d)`.

  The two reads always name the same scope, so `ppm` is the value the canonical sampler uses for that scope. One preview cell is therefore one canvas pixel of that scope: with `ppm` 16 (project, scope Library) the step is `[0.0625, 0.0625]` m and the 24 × 24 block covers 1.5 m; with a document override `pixels_per_metre` 20 (scope This document) the step is `[0.05, 0.05]` m and the block covers 1.2 m. The 96 × 96 px grid draws each sample as a 4 × 4 px cell.
- Preview source by scope. Scope Library samples the library pattern: the query is sent with `pattern` = the focused pattern. Scope This document samples the effective pattern of the active document, the library pattern with that document's tune (`effective_pattern`, `rendering/art-direction/pattern-tunes.md`): the same query is sent with the active `document`, a parameter that `pattern-tunes.md` states and that the parameter list of `qry:material.sample_pattern` in `commands-material.md` does not yet list (raised as DEF-ART-R7-931). The panel never builds the tuned preview itself and never samples the library pattern when the scope is This document.

### Controls

| Control | Command |
|---|---|
| Scope radio group, `Library` and `This document` | Session-local choice (`PanelLocalState`); sends no command. `This document` is disabled with the reason "This document has no art direction override" when the document has no override (`err:artdir.no_override` is never reached) |
| Parameter fields of the kind, scope Library | One field commit sends one `cmd:material.pattern_update` with the whole `PatternSpec` |
| Parameter fields of the kind, scope This document | One field commit sends one `cmd:artdir.set_pattern_tune { document, pattern, kind }` with the whole `kind` value; the variant is the library pattern's variant and is not editable in this scope; `name`, `seed_key`, `polarity` and the circumferential period are read-only in this scope (a tune changes `kind` parameters only) |
| `Use library pattern` (scope This document, enabled when the pattern has a tune) | `cmd:artdir.clear_pattern_tune { document, pattern }`, one envelope; the fields then show the library values |

Fields are checked against the ranges of `materials-patterns.md` before sending, with `err:panel.invalid_number` in the tooltip and no envelope. A refusal that still arrives (`err:material.pattern_invalid` with its path, `err:artdir.tune_not_found`, `err:artdir.non_finite`) is shown under the fields. The row "Library value" always shows the library parameter beside the effective one.

### Selection

The focused pattern is the one chosen in the patterns panel. The focused parameter field is panel-local focus; the panel writes no selection.

### States

| State | Text |
|---|---|
| No pattern | "No pattern is open. Choose one in the patterns panel." |
| No override (scope This document) | "This document has no art direction override. Create one in the art direction panel to tune patterns for it." |
| Tuned | The row "Library value" names the tuned parameters and offers `Use library pattern` |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Copy parameter value (local action `CopyText` of the field text); Reset field to the library value (scope This document: `cmd:artdir.set_pattern_tune` with the library value of that parameter, one envelope); Use library pattern (`cmd:artdir.clear_pattern_tune`, as the Controls table).

### Keyboard

Tab moves through the scope group and the parameter fields in layout order; ArrowLeft and ArrowRight change the scope when the group has focus; Enter commits a field draft; Escape restores the stored value.

### Accessibility

The scope group is a `radiogroup` named "Pattern scope"; each field name reads the parameter, value and unit, for example "Duty, 0.25"; the tuned row reads "Tuned in this document, duty 0.55, library 0.25".

### Native and browser

Identical.

### REQ-UI-830 — One command per field commit
- **Statement:** A committed parameter field sends exactly one command: `cmd:material.pattern_update` with the whole `PatternSpec` in scope Library, `cmd:artdir.set_pattern_tune` with the whole `kind` in scope This document; a draft that is not committed sends nothing.
- **Priority:** must

#### AC-UI-830.1 — One envelope per commit
- **Criterion:** Editing duty from 0.25 to 0.4 in scope Library sends one `cmd:material.pattern_update` whose spec equals the previous spec except `duty` 0.4; the same edit in scope This document sends one `cmd:artdir.set_pattern_tune` with `kind` equal to the previous kind except `duty` 0.4 and sends no `cmd:material.pattern_update`; typing 3 characters into a field without committing sends 0 envelopes, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scope("Library"), pattern_spec(duty(0.25))].
do := [edit_duty(0.4), switch_scope("This document"), edit_duty(0.4), type_uncommitted_chars(3)].
expect := [library_envelopes == [cmd:material.pattern_update(spec_with(duty(0.4)))], document_envelopes == [cmd:artdir.set_pattern_tune(kind_with(duty(0.4)))], pattern_update_in_document_scope == 0, uncommitted_envelopes == 0, differences == 0].
```

### REQ-UI-831 — Preview is sampled from the canonical sampler
- **Statement:** The preview shows the values of `qry:material.sample_pattern` for the focused pattern, tiled 3 × 3, and sends no command.
- **Priority:** must

#### AC-UI-831.1 — Sampled values
- **Criterion:** Two cases, each with `origin` [0, 0], `width` 24 and `height` 24. (a) Project `pixels_per_metre` 16 and scope Library: the preview sends `qry:material.sample_pattern` with `step` [0.0625, 0.0625] and no `document`. (b) Project `pixels_per_metre` 16, a document override of `pixels_per_metre` 20 for the active document, and scope This document: the preview sends `qry:material.sample_pattern` with `document` Some(active document) and `step` [0.05, 0.05], and the `ppm` it uses is the value of `qry:artdir.effective { scope: Document(active document) }`, which is 20, not 16. In both cases, for a pattern and a 24 × 24 sample, the preview cell (i, j) equals element `j * 24 + i` of the query result for every cell, the 3 × 3 tiling repeats that block with no cell changed, and 20 pan and zoom gestures of the preview send 0 envelopes, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenario("library", project_ppm(16), scope("Library")), scenario("document", project_ppm(16), document_override_ppm(20), scope("This document")), pattern("focused"), sample_block(24, 24), origin([0, 0])].
do := [open_preview("library"), open_preview("document"), pan_zoom_gestures(20)].
expect := [sample_step("library") == [0.0625, 0.0625], sample_has_document("library") == false, sample_document("document") == Some("active"), sample_step("document") == [0.05, 0.05], ppm_used("document") == 20, preview_cell_rule_holds_all_cells == true, tiling_repeats_block_unchanged == true, pan_zoom_envelopes == 0, differences == 0].
```

### REQ-UI-873 — Scope This document and Use library pattern
- **Statement:** In scope This document an edit goes to the document override only and `Use library pattern` removes the tune; neither changes a library entry.
- **Priority:** must

#### AC-UI-873.1 — Tune and clear
- **Criterion:** In scope This document, one committed edit sends one `cmd:artdir.set_pattern_tune`, the library entry (`qry:material.list`) is unchanged afterwards, `Use library pattern` then sends one `cmd:artdir.clear_pattern_tune` after which the fields show the library values; with no override the `This document` radio is disabled and sends 0 envelopes when activated, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scope("This document"), document_with_override(), pattern("focused"), runs(10)].
do := [commit_one_edit(), click("Use library pattern"), activate_scope("This document", no_override_document())].
expect := [envelopes_after_commit == [cmd:artdir.set_pattern_tune()], library_entry_after == library_entry_before, envelopes_after_clear == [cmd:artdir.clear_pattern_tune()], fields_show_library_values == true, no_override_radio_envelopes == 0, differences_over_runs == 0].
```

### TEST-UI-830 — Field commit envelope
- **Verifies:** AC-UI-830.1
- **Method:** ui-interaction

### TEST-UI-831 — Preview values
- **Verifies:** AC-UI-831.1
- **Method:** ui-interaction

### TEST-UI-873 — Scope and clear
- **Verifies:** AC-UI-873.1
- **Method:** ui-interaction
