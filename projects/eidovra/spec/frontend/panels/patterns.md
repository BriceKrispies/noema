# Patterns

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-828 to REQ-UI-829. The `Pattern` type and its commands are ART's
(`cmd:material.pattern_create`, `cmd:material.pattern_update`, `cmd:material.pattern_remove`, `qry:material.sample_pattern`,
`qry:material.list`). Naming follows rulings-r1 R8 and R6.6: the type is `Pattern`, owned by ART. The registry row
`ui:panel.pattern` (named "Patterns") is in `application-shell/panel-registry.md` §1.

## Patterns panel (`ui:panel.pattern`)

Lists the patterns of the project library and creates, duplicates and removes them. A pattern is a procedural definition (`type:Pattern`, a `PatternKind` with numeric parameters) that materials use for their shading bands. The focused pattern is shown in the pattern editor
(`pattern-editor.md`).

### Layout (px)

```
+-- Patterns --------------------------------- [+ pattern] [dup] [del] --+ 24
| Name           Kind       Repeat   Used by             Preview             | 20
| bars           Stripes    0.50 m   bark, moss          [bars]              | 20
| dots           Spots      0.40 m   stone               [dot]               | 20
| (none)         —          —        —                   —                   | 20
+-----------------------------------------------------------------------------+
| 2 patterns · 3 materials use a pattern                                      | 20
+-----------------------------------------------------------------------------+
```

- The preview is a 48 × 48 px grid drawn from `qry:material.sample_pattern`; the Repeat column is the repeat length of the kind (`period_m`, `cell_m`, `row_height_m` or `streak_period_m`).

### Data source

- `qry:material.list` for the materials and the patterns each one uses.
- `qry:material.sample_pattern` for the preview of the focused pattern.

### Controls

| Control | Command |
|---|---|
| `+ pattern` | A form of the `PatternSpec` fields (name, seed_key, polarity, circumferential period, kind and its parameters); Create is disabled until every field is inside the ranges of `rendering/art-direction/materials-patterns.md`; sends `cmd:material.pattern_create` with the `PatternSpec` |
| `dup` | `cmd:material.pattern_create` with a copy of the focused pattern's `PatternSpec` and a free name |
| `del` | `cmd:material.pattern_remove`; disabled with the reason "Used by 3 materials" while any material uses it |
| Name field | `cmd:material.pattern_update` with the whole pattern value |

### Selection

The focused pattern is panel-local focus. The material that uses it is shown through `Material` selection in the
materials panel; the patterns panel itself writes no selection.

### States

| State | Text |
|---|---|
| No patterns | "No patterns. Use + pattern." |
| Pattern in use | Delete disabled with the count of materials |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Edit (opens the pattern editor); Duplicate; Delete (when not in use); Copy name.

### Keyboard

Listbox model; Enter opens the pattern editor on the focused pattern; Delete starts the removal when enabled.

### Accessibility

Each row name reads the pattern, its kind and how many materials use it.

### Native and browser

Identical.

### REQ-UI-828 — Removal refused while in use
- **Statement:** Delete is disabled while any material uses the pattern, and shows the number of those materials; no command is sent.
- **Priority:** must

#### AC-UI-828.1 — Disabled delete
- **Criterion:** For a pattern used by three materials, Delete is disabled with "Used by 3 materials" and activating it sends zero envelopes; for an unused pattern, Delete sends exactly one `cmd:material.pattern_remove`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pattern_used_by(3), pattern_unused()].
do := [activate("Delete", pattern_used_by(3)), activate("Delete", pattern_unused())].
expect := [delete_disabled_used == true, delete_reason_used == "Used by 3 materials", envelopes_after_used_delete == 0, envelopes_after_unused_delete == 1, unused_delete_envelope == cmd:material.pattern_remove()].
```

### REQ-UI-829 — Name edits are whole values
- **Statement:** A name edit sends one `cmd:material.pattern_update` with the whole pattern value and the new name.
- **Priority:** must

#### AC-UI-829.1 — Envelope per edit
- **Criterion:** Renaming a pattern twice sends two `cmd:material.pattern_update` envelopes, each with the whole value, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pattern("bars")].
do := [rename(pattern("bars"), "name_1"), rename(pattern("bars"), "name_2")].
expect := [envelopes_sent == 2, envelope_names_all == "material.pattern_update", each_envelope_carries_whole_value == true, differences == 0].
```

### TEST-UI-828 — Delete gate
- **Verifies:** AC-UI-828.1
- **Method:** ui-interaction

### TEST-UI-829 — Whole value update
- **Verifies:** AC-UI-829.1
- **Method:** ui-interaction
