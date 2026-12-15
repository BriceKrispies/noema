# Generator source

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-820 to REQ-UI-821. The generator source, its canonical text
and its check are SYN's (`qry:generator.format`, `qry:generator.check`, `qry:generator.get`,
`cmd:generator.replace_source`). The text is a printed view of the stored definition, never the store itself (ADR-0015).
The registry row `ui:panel.generator_source` is in `application-shell/panel-registry.md` §1.

## Generator source panel (`ui:panel.generator_source`)

Shows the canonical text of the focused generator version and lets the user replace it. The text is the printed view of
the stored Noema definitions; the panel parses nothing into the store itself. A replacement goes through the check of the
source first, and it takes effect only through `cmd:generator.replace_source`.

### Layout (px)

```
+-- Generator source: trunk (v3) --------------------- [check] [apply] --+ 24
|  1  generator trunk {                                                    | 18
|  2    param height: range 1 .. 12 = 6                                    | 18
|  3    param taper: unit = 0.4                                            | 18
|  4    node base = cylinder(radius: taper, height: height)                | 18
|  5  }                                                                    | 18
+-------------------------------------------------------------------------+
| Check: 0 errors · 0 warnings · version 3 is current                       | 20
+-------------------------------------------------------------------------+
```

- A monospaced text area of 18 px lines with a line-number gutter of 40 px. The example text is illustrative of the layout only.

### Data source

- `qry:generator.get` for the version record and `qry:generator.format` for the canonical text of that version.
- `qry:generator.check` for the diagnostics of an edited text; it stores nothing.

### Controls

| Control | Command |
|---|---|
| Check | `qry:generator.check` on the edited text; sends no command |
| Apply | `cmd:generator.replace_source` with the checked text, enabled only when the last check has zero errors |
| Revert | Restores the canonical text of the current version; sends no command |

### Selection

The text cursor and the selected range are local to the text area. No domain selection is written.

### States

**Text table: ui:panel.generator_source.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_generator` | `"No generator is open. Choose one in the generator graph panel."` | `-` | `REQ-UI-820` |
| 2 | `loading(Request)` | `"Loading"` | `-` | `REQ-UI-820` |
| 3 | `error(Code, Message)` | `"{code} - {message}"` | `-` | `REQ-UI-820` |
| 4 | `apply_unchecked` | `"Check the text before applying."` | `-` | `REQ-UI-820` |
| 5 | `apply_blocked(Errors)` | `"Fix the {count} {count, plural, one {error} other {errors}} before applying."` | `count (en-1)` | `REQ-UI-820` |
| 6 | `diagnostic(Line, Code)` | `"{code} on line {line}"` | `-` | `REQ-UI-820` |
| 7 | `apply_refused(Line, Code)` | `"{code} on line {line}"` | `-` | `REQ-UI-820` |
| 8 | `true` | `"Check: {count} {count, plural, one {error} other {errors}}, version {version} is current"` | `count (en-1)` | `REQ-UI-820` |

Six states: ready (row 8), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (rows 4 to 5), and the panel-specific states (rows 6 to 7).

| State | Text |
|---|---|
| No generator | row 1 of the text table |
| Errors in the text | The diagnostics list under the text, each with row 6 of the text table |
| Apply refused | The refusal of `cmd:generator.replace_source`, shown with row 7 of the text table |
| Loading, error | As `common.md` §2 and §8 (rows 2 and 3 of the text table) |

### Context menu

Copy; Paste; Check; Apply (enabled as the Controls table).

### Keyboard

Text editing keys of the text area. Ctrl+Enter runs Check; Ctrl+S runs Apply when enabled.

### Accessibility

The text area is labelled "Generator source, version 3". Each diagnostic row names its line and its code.

### Native and browser

Identical.

### REQ-UI-820 — Apply needs a clean check
- **Statement:** Apply is disabled until the text has been checked with zero errors, and it sends exactly one `cmd:generator.replace_source` with the checked text.
- **Priority:** must

#### AC-UI-820.1 — Gate
- **Criterion:** Apply on an unchecked text sends zero envelopes; after a check with zero errors, Apply sends exactly one `cmd:generator.replace_source`; after an edit that adds an error, Apply is disabled again.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generator_source_panel("trunk"), unchecked_text(), checked_text_zero_errors(), text_with_added_error()].
do := [click("Apply"), check(checked_text_zero_errors()), click("Apply"), edit_text(text_with_added_error())].
expect := [envelopes_after_unchecked_apply == 0, envelopes_after_clean_apply == 1, replace_source_sent == cmd:generator.replace_source(checked_text_zero_errors()), apply_enabled_after_error_edit == false].
```

### REQ-UI-821 — Check stores nothing
- **Statement:** Check uses `qry:generator.check` and sends no command; a check of a text with errors leaves the stored version unchanged.
- **Priority:** must

#### AC-UI-821.1 — No envelope from check
- **Criterion:** Ten checks of an invalid text send zero envelopes, and `qry:generator.get` returns the same version identity before and after.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [invalid_text(), generator("trunk")].
do := [check(invalid_text(), 10)].
expect := [envelopes_sent == 0, identity_of(qry:generator.get(generator("trunk")), "before") == identity_of(qry:generator.get(generator("trunk")), "after"), checks_run == 10].
```

### TEST-UI-820 — Apply gate
- **Verifies:** AC-UI-820.1
- **Method:** ui-interaction

### TEST-UI-821 — Check stores nothing
- **Verifies:** AC-UI-821.1
- **Method:** integration
