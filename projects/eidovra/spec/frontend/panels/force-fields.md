# Force fields

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-818 to REQ-UI-819. Force fields, their sampling and the
replacement command are PHY's (`physics/commands.md` `cmd:sim.set_force_fields`, `cmd:physics.force_default_set`;
`physics/queries.md` `qry:sim.field_sample`, `FieldSample`). The registry row `ui:panel.force_fields` is in
`application-shell/panel-registry.md` §1.

## Force fields panel (`ui:panel.force_fields`)

Lists the force fields of the simulation (wind, gravity zones, point attractors and the others PHY defines), edits each
field's parameters, and probes the field strength at a point. The panel edits the field list as one value.

### Layout (px)

```
+-- Force fields ------------------------------- [+ field v] [del] --+ 24
| Kind        Name       Strength   Region                          | 20
| wind        breeze     1.5 m/s    box 4 × 4 × 2 m                  | 20
| attractor   pull       -0.8       sphere r 1.0 m                   | 20
+---------------------------------------------------------------------+
| Probe at (1.0, 0.0, 2.0) m  ->  displacement (0.02, 0.00, 0.00) m  | 24
+---------------------------------------------------------------------+
```

### Data source

- The field list of the active simulation asset (PHY) as the document's physics state, and the defaults through
  `qry:physics.describe`.
- `qry:sim.field_sample` for the probe readout at the probe point.

### Controls

| Control | Command |
|---|---|
| Field fields (kind, name, strength, region) | `cmd:sim.set_force_fields` with the whole field list |
| `+ field`, `del` | `cmd:sim.set_force_fields` with the list changed by one entry |
| Default fields for the asset | `cmd:physics.force_default_set` |
| Probe point | Sends no command; calls `qry:sim.field_sample` |

Each edit replaces the whole list. The probe field sends no command.

### Selection

A field row is panel-local focus. Force fields are not `SelectionTarget` kinds.

### States

| State | Text |
|---|---|
| No fields | "No force fields. Use + field." |
| Simulation not built | "Build the simulation to probe the fields." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Duplicate; Delete; Set probe to this field's region centre.

### Keyboard

Listbox model; Enter opens the field's editor; Delete removes the focused field after confirmation.

### Accessibility

Each row names the kind, name and strength with the unit, for example "wind, breeze, 1.5 metres per second".

### Native and browser

Identical.

### REQ-UI-818 — Whole-list replacement
- **Statement:** Each edit to the field list sends exactly one `cmd:sim.set_force_fields` with the complete list after the edit.
- **Priority:** must

#### AC-UI-818.1 — Complete list
- **Criterion:** Adding one field to a list of two sends one envelope whose list has three entries, the first two unchanged, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.field_list_after_add(ui.two_fields())) == 3 and ui.field_list_after_add(ui.two_fields()) == array.concat(ui.two_fields(), [ui.added_field()])).
evidence := concrete.
```

### REQ-UI-819 — Probe reads only
- **Statement:** The probe calls `qry:sim.field_sample` and sends no command.
- **Priority:** must

#### AC-UI-819.1 — No envelope from probe
- **Criterion:** Moving the probe through 30 points sends zero envelopes and makes 30 `qry:sim.field_sample` calls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.force_fields"), probe_points(30)].
do := [move_probe("ui:panel.force_fields", probe_points(30))].
expect := [envelopes_sent == 0, field_sample_calls == 30].
```

### TEST-UI-818 — Whole list
- **Verifies:** AC-UI-818.1
- **Method:** unit

### TEST-UI-819 — Probe read only
- **Verifies:** AC-UI-819.1
- **Method:** ui-interaction
