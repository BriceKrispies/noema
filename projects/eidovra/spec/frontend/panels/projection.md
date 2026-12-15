# Projection

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-834 to REQ-UI-835. The projection, the pixels-per-metre value and
the scale are ART's (`cmd:artdir.set_projection`, `cmd:artdir.set_pixels_per_metre`, `cmd:artdir.set_scale`;
`qry:artdir.effective`). The registry row `ui:panel.projection` is in `application-shell/panel-registry.md` §1. The
art-direction panel (`art-direction.md`) keeps the overall preset and the other art settings.

## Projection panel (`ui:panel.projection`)

Sets how the scene is projected to the pixel grid: the projection kind, the pixels per metre and the scale of the view.
The panel shows the effective value of each setting and its source. Changing the projection changes the render, so every
edit is one explicit command with no live preview by default.

### Layout (px)

```
+-- Projection -------------------------------------------- right --+ 24
| Projection       [ oblique v ]          source: preset              | 24
| Pixels per metre [ 32 ]  m⁻¹            source: document override   | 24
| Scale            [ 1 : 1 ]              source: project             | 24
| Pixel grid       32 × 32 px per tile at 1 : 1                       | 20
+------------------------------------------------------------------------+
```

- The "Pixel grid" line is computed from the other values on the screen; it stores nothing.

### Data source

- `qry:artdir.effective` for each setting, its effective value and its source.

### Controls

| Control | Command | Range or rule |
|---|---|---|
| Projection drop-down | `cmd:artdir.set_projection` | the kinds the art direction defines |
| Pixels per metre field | `cmd:artdir.set_pixels_per_metre` | the owner's range (ART) |
| Scale field | `cmd:artdir.set_scale` | the owner's range (ART) |

Each field is committed on Enter or on focus loss, and sends one command. Out-of-range values show the owner's refusal
and send nothing.

### Selection

None. The panel writes no selection.

### States

| State | Text |
|---|---|
| No art direction | "No art direction is set for this project." |
| Value refused | The refusal code and message of the art direction command, shown under the field |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Reset to the preset value (a whole-value `cmd:artdir.set_projection` with the preset's kind); Copy value.

### Keyboard

Tab order follows the rows; Enter commits a field; Escape restores the field's effective value without sending.

### Accessibility

The pixels-per-metre field is labelled "Pixels per metre" with its unit. Each source label is part of the row's name.

### Native and browser

Identical.

### REQ-UI-834 — Commit sends one command
- **Statement:** Each committed field change sends exactly one command for that setting; Escape sends nothing.
- **Priority:** must

#### AC-UI-834.1 — One envelope per commit
- **Criterion:** Typing 24 and pressing Enter sends one `cmd:artdir.set_pixels_per_metre` with the value 24; typing 25 and pressing Escape sends zero envelopes and the field shows the effective value again.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [projection_panel(), effective_pixels_per_metre()].
do := [type_text("24"), key("Enter"), type_text("25"), key("Escape")].
expect := [envelopes_after_enter == [cmd:artdir.set_pixels_per_metre(24)], envelopes_after_escape == 0, field_value_after_escape == effective_value()].
```

### REQ-UI-835 — Source label
- **Statement:** Each row shows the source of its effective value as the owner reports it: preset, project or document override.
- **Priority:** must

#### AC-UI-835.1 — Labels
- **Criterion:** For a document with one override and two inherited settings, the rows read "document override", "project" and "preset" as reported by `qry:artdir.effective`, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(source_labels(artdir_setup(1, 2)) == ["document override", "project", "preset"] and source_labels(artdir_setup(1, 2)) == artdir_effective_sources(artdir_setup(1, 2))).
evidence := concrete.
```

### TEST-UI-834 — Commit envelope
- **Verifies:** AC-UI-834.1
- **Method:** ui-interaction

### TEST-UI-835 — Source labels
- **Verifies:** AC-UI-835.1
- **Method:** unit
