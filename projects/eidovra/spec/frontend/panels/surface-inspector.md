# Surface inspector

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-848 to REQ-UI-849. Surfaces, part identities and the surface metric
are GEO's (`cmd:geometry.set_surface`, `cmd:geometry.assign_parts`; `qry:geometry.surface_metric`, `qry:geometry.check_mesh`;
EXP's surface texture rules apply to export, rulings-r1 R5.7). The registry row `ui:panel.surface_inspector` is in
`application-shell/panel-registry.md` §1.

## Surface inspector panel (`ui:panel.surface_inspector`)

Shows the surface parameters of the focused part of a mesh: its parametrization, its part identity and the metric position of
the sample under the probe. It sets the surface parameters and the part assignment through the geometry commands, and it
reports the mesh checks GEO defines.

### Layout (px)

```
+-- Surface inspector --------------------------------------------+ 24
| Part        torso_front        id 3                             | 20
| Surface     cylinder, u 0..1 wrap, v 0..1                        | 20
| Scale u  [ 1.00 ]   Scale v  [ 1.00 ]   Offset u [ 0.00 ]        | 24
| Probe (0.25, 0.40)  -> metric (0.031, 0.412) m                   | 20
| Mesh check: 0 issues                                             | 20
+------------------------------------------------------------------+
```

### Data source

- The part record and surface parameters of the focused node (GEO).
- `qry:geometry.surface_metric` for the metric position of the probe sample.
- `qry:geometry.check_mesh` for the mesh issue list shown under the parameters.

### Controls

| Control | Command |
|---|---|
| Surface fields (kind, scale, offset, wrap) | `cmd:geometry.set_surface` with the whole surface value of the part |
| Part name and identity | `cmd:geometry.assign_parts` |
| Probe point field | Sends no command; calls `qry:geometry.surface_metric` |

### Selection

The inspected node is selected as a `Node` kind through `selection.items`. The part is a sub-element of the node and is shown
as panel-local focus.

### States

| State | Text |
|---|---|
| No node selected | "Select a node with a surface." |
| No surface on the node | "This node has no surface parameters." |
| Mesh issues | The issue list of `qry:geometry.check_mesh`, each with its code |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Copy surface parameters; Reset scale and offset (a whole-value `cmd:geometry.set_surface` with the default values).

### Keyboard

Tab order follows the fields; Enter commits a field and sends one command; Escape restores the stored value.

### Accessibility

Each field is labelled with its unit (for example "Scale u, unitless"). The mesh check line is a polite live region.

### Native and browser

Identical.

### REQ-UI-848 — Whole surface value per commit
- **Statement:** Each committed surface field sends one `cmd:geometry.set_surface` with the whole surface value of the part.
- **Priority:** must

#### AC-UI-848.1 — Envelope per commit
- **Criterion:** Committing scale u as 1.5 sends one `cmd:geometry.set_surface` whose surface value has scale u = 1.5 and all other fields equal to their previous values, with zero differences; Escape sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [part_with_surface("torso_front")].
do := [commit_scale_u(1.5), edit_scale_u_then_escape()].
expect := [envelopes_after_commit == 1, envelope == cmd:geometry.set_surface(surface(scale_u(1.5), other_fields_equal_previous())), envelopes_after_escape == 0, differences == 0].
```

### REQ-UI-849 — Probe reads the metric
- **Statement:** The probe shows the metric position that `qry:geometry.surface_metric` returns for the probe sample, and sends no command.
- **Priority:** must

#### AC-UI-849.1 — Probe readout
- **Criterion:** For the probe (0.25, 0.40) on the fixture part, the panel shows the metric position returned by the query with zero differences, and sends zero envelopes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_part()].
do := [set_probe(0.25, 0.40)].
expect := [probe_readout == qry:geometry.surface_metric(fixture_part(), probe(0.25, 0.40)), differences == 0, envelopes_sent == 0].
```

### TEST-UI-848 — Surface commit
- **Verifies:** AC-UI-848.1
- **Method:** ui-interaction

### TEST-UI-849 — Probe readout
- **Verifies:** AC-UI-849.1
- **Method:** integration
