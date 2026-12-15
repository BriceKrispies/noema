# Document overrides

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-816 to REQ-UI-817. The art-direction override record and its
commands are ART's (`cmd:artdir.override_create`, `cmd:artdir.override_remove`); the effective value that an override
changes is `qry:artdir.effective`. The registry row `ui:panel.document_overrides` is in
`application-shell/panel-registry.md` §1. The art direction panel itself is `art-direction.md` in this directory.

## Document overrides panel (`ui:panel.document_overrides`)

Lists the art-direction values that this document overrides, each with the value of the preset or the project it replaces.
The panel creates and removes overrides. It does not change the art direction itself; that is `ui:panel.art_direction`.

### Layout (px)

```
+-- Document overrides ------------------------------------- [+ override] --+ 24
| Setting            Project value    Document value    Source              | 20
| Pixels per metre   32               24                override            | 20
| Dither threshold   0.50             0.50              project (no override)| 20
+-----------------------------------------------------------------------------+
| 1 override · document fox_sprite                                            | 20
+-----------------------------------------------------------------------------+
```

- The rows are the settings for which `qry:artdir.effective` reports a document value.

### Data source

- `qry:artdir.effective` for each setting: the effective value and its source (preset, project or document).

### Controls

| Control | Command |
|---|---|
| `+ override` (on a setting row) | `cmd:artdir.override_create`, which copies the current effective value into the document |
| Remove override | `cmd:artdir.override_remove`, after the confirmation of REQ-UI-817 |

The panel writes the document value through the override commands only. It never writes the project value.

### Selection

The focused row is panel-local focus. The panel writes no selection.

### States

| State | Text |
|---|---|
| No override | "No document overrides. Art direction comes from the project." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Create override (on a setting without one); Remove override (on a setting with one); Show in art direction (local action `OpenPanel(ArtDirection)`).

### Keyboard

Listbox model; Enter on a row without an override creates it; Delete on a row with one starts the removal.

### Accessibility

Each row name reads the setting, its effective value and the source, for example "Pixels per metre, 24, document override".

### Native and browser

Identical.

### REQ-UI-816 — Create copies the effective value
- **Statement:** Create override sends one `cmd:artdir.override_create` and the new document value equals the effective value shown before the command.
- **Priority:** must

#### AC-UI-816.1 — Copy on create
- **Criterion:** Creating an override on a setting whose effective value is 32 sends one envelope, and the row then shows the document value 32 with source "document override", with zero differences over five settings.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [settings(5), setting_effective_value(32)].
do := [repeat(5, create_override_on_setting())].
expect := [override_create_envelopes_per_setting == 1, row_document_value == 32, row_source == "document override", differences == 0].
```

### REQ-UI-817 — Removal needs confirmation
- **Statement:** Remove override sends `cmd:artdir.override_remove` only after confirmation; Cancel sends nothing and the override stays.
- **Priority:** must

#### AC-UI-817.1 — Confirmed removal
- **Criterion:** Cancel sends zero envelopes and leaves the row unchanged; Confirm sends exactly one `cmd:artdir.override_remove`, and the row then shows the project value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [override_on_setting()].
do := [click(remove()), click(cancel()), click(remove()), click(confirm())].
expect := [envelopes_after_cancel == 0, row_unchanged_after_cancel == true, override_remove_envelopes == 1, row_value_after_confirm == project_value].
```

### TEST-UI-816 — Create copies value
- **Verifies:** AC-UI-816.1
- **Method:** integration

### TEST-UI-817 — Confirmed removal
- **Verifies:** AC-UI-817.1
- **Method:** ui-interaction
