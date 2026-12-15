# Log

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-435 to REQ-UI-439. Diagnostic records and their levels
are ARCH's (`architecture/diagnostics.md`); this panel is `ui:panel.log`, the surface that file names.

## ui:panel.log — Log

Shows the diagnostic records of the session: the ring of `DiagRing` records (capacity 1 024, ARCH) filtered by level,
source and text. It is read-only apart from clearing the ring and changing the minimum level.

### Layout (px)

```
+-- Diagnostics -------------------- level [info v]  source [all v]  [filter ____] [clear] --+ 24
| time      level  source       message                                                       | 20
| 10:42:11  warn   validate     layer 'Shading' has no pixels in frame 3                      | 20
| 10:42:09  info   export       compiled forest_rt (12 files)                                 | 20
| 10:41:57  error  generator    err:generator.param_out_of_range  trunk height out of range        | 20
+------------------------------------------------------------------------------------------------+
| 4 of 412 records shown · 0 dropped                                                            |
+------------------------------------------------------------------------------------------------+
```

- Columns: time 64 px (local clock, metadata only), level 48 px (colour and text: `info`, `warn`, `error`, `debug`),
  source 96 px, message flexible.
- Error records show their `err:` code before the message.

### Data source

- `qry:diag.records` with the level, source and text filter as parameters; the panel never filters in memory when the
  query supports the filter.
- `DiagRing` dropped count from the same query result for the footer.

### Controls

| Control | Command |
|---|---|
| Level drop-down | `cmd:diag.set_level` (minimum level for recording) |
| Clear | `cmd:diag.clear` |
| Source drop-down | view filter only |
| Filter field | view filter only |
| Copy record | local action `CopyText` of the one-line text of the record (`common.md` §6); sends no envelope |

Writing diagnostics from the panel is impossible; `cmd:diag.record` is for the core and boundaries (ARCH) and has no
panel surface.

### Selection

A record row is panel-local; it is not a domain selection.

### States

| State | Text |
|---|---|
| No records | "No diagnostics recorded in this session." |
| Filtered out | "No record matches the filter." |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Copy message (`CopyText` of the message); Copy as JSON (`CopyText` of the record as canonical JSON); Filter to this source (`SetFilter` of the source name; the text filter matches the source column as well as the message); Filter to this level (`SetFilter` of the level word).

### Keyboard

Listbox model; Ctrl+C copies the focused record's message.

### Accessibility

Rows are `listitem`s with level and message in the name. New error records are announced through an assertive live
region once per record.

### Native and browser

Identical.

### REQ-UI-435 — Records from query
- **Statement:** The panel lists the records of `qry:diag.records` in ring order, newest first, with the footer count and dropped count.
- **Priority:** must

#### AC-UI-435.1 — Order and counts
- **Criterion:** For a ring of 412 records with 0 dropped and all 412 shown, the footer reads "412 of 412 records shown · 0 dropped"; with a filter that matches 3 records, it reads "3 of 412 records shown · 0 dropped"; the top row is the newest, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.footer(ui.ring_records(412), ui.no_filter(), 0) == "412 of 412 records shown · 0 dropped" and ui.footer(ui.ring_records(412), ui.filter_matching(3), 0) == "3 of 412 records shown · 0 dropped") & all(R, ui.diag_ring, holds(ui.record_count(R) == 412) => holds(ui.top_row(R) == ui.newest_record(R))).
evidence := [concrete, universal].
```

### REQ-UI-436 — Level changes recording
- **Statement:** The level drop-down sends one `cmd:diag.set_level` and changes no other record.
- **Priority:** must

#### AC-UI-436.1 — One envelope
- **Criterion:** Changing the level sends exactly one `diag.set_level` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [diagnostics_panel()].
do := [change_level_dropdown()].
expect := [set_level_envelopes == 1].
```

### REQ-UI-437 — Clear
- **Statement:** Clear sends one `cmd:diag.clear` after confirmation, and the ring is empty after it.
- **Priority:** must

#### AC-UI-437.1 — Empty after clear
- **Criterion:** After Clear and confirm, the records query returns zero records; Cancel sends nothing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [ring_with_records()].
do := [click(clear()), click(cancel()), click(clear()), click(confirm()), query_records()].
expect := [envelopes_after_cancel == 0, records_after_confirm == 0].
```

### REQ-UI-438 — Error codes shown
- **Statement:** An error record shows its `err:` code before its message.
- **Priority:** must

#### AC-UI-438.1 — Prefix
- **Criterion:** An error record whose code is `generator.param_out_of_range` shows "err:generator.param_out_of_range" as the first text of its message, before the message text, with zero exceptions over all error records (one code in the input, the same code in the expected text; DEF-UI-R1-348).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, ui.error_record, holds(ui.first_text_of_message(E) == str.concat("err:", ui.code_text(E)))).
evidence := universal.
```

### REQ-UI-439 — Assertive announcement once
- **Statement:** Each new error record is announced once through an assertive live region. A record is new when its `seq` is greater than the highest `seq` already announced (DEF-UI-R1-349, DEF-UI-R7-564; `seq` is the strictly increasing `u64` field of `type:DiagRecord`, `architecture/diagnostics.md`, assigned when the record is appended and never reused, REQ-ARCH-094).
- **Priority:** must

#### AC-UI-439.1 — Single announcement
- **Criterion:** Ten new error records with `seq` 41 to 50 produce exactly ten announcements, a re-render of the same records produces none, and a ring trim that drops the records with `seq` 1 to 6 produces none; a record with `seq` 51 produces exactly one more.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [error_records_seq(41, 50), announced_up_to(40)].
do := [append_error_records(41, 50), rerender_same_records(), trim_ring_dropping_seq(1, 6), append_error_record(51)].
expect := [announcements_for_41_to_50 == 10, announcements_on_rerender == 0, announcements_on_trim == 0, announcements_for_51 == 1].
```

### TEST-UI-435 — Records and counts
- **Verifies:** AC-UI-435.1
- **Method:** unit

### TEST-UI-436 — Level envelope
- **Verifies:** AC-UI-436.1
- **Method:** ui-interaction

### TEST-UI-437 — Clear
- **Verifies:** AC-UI-437.1
- **Method:** integration

### TEST-UI-438 — Error prefix
- **Verifies:** AC-UI-438.1
- **Method:** unit

### TEST-UI-439 — Announcements
- **Verifies:** AC-UI-439.1
- **Method:** ui-interaction
