# Physics parameters

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-375 to REQ-UI-379.

## ui:panel.physics_params — Physics parameters

Shows and edits the physics of the selected asset or node: its bodies (PHY `PhysicsBody`), colliders
(`Collider`), constraints (`Constraint`), the physical material, and the simulation configuration
(`SimConfig`: step rate and substeps). The solver is XPBD at a fixed step (ADR-0601, ADR-0602); the panel
edits parameters only, and playback is the sandbox's (`cmd:sim.*`, owned by PHY).

### Layout (px)

```
+-- Physics: oak_tree_17 --------------------------------------------- [sandbox: stopped] --+ 24
| v Body "trunk"    dynamic   mass 120.0 kg   gravity [x]                                    | 20
|      Collider     capsule  radius 0.18 m  half-height 2.1 m                                | 24
|      Material     wood  friction 0.6  restitution 0.1                                     | 24
| > Constraint "trunk-crown"  distance  rest 2.0 m                                          | 20
| ------------------------------------------------------------------------------------------- |
| Sim config   step rate [ 120 ] Hz   substeps [ 4 ]   (fixed; changing stops the sandbox)   | 24
+---------------------------------------------------------------------------------------------+
```

- Collider kinds in version 1 (ADR-0759): sphere, capsule and box. The drop-down lists these three only. Convex
  hulls are not offered: ADR-0759 refuses them at export with `err:export.collider_unsupported`, and an offered kind the
  export refuses would be a control that always fails (DEF-UI-R1-336). The panel shows the kind and its dimensions.
- Constraint kinds in export version 1 (ADR-0759): `Fixed`, `Hinge`, `Ball` and `Distance`. The drop-down lists those
  four and no others.

### Restrictions

- Step rate range 30 to 1 000 Hz and substeps 1 to 16 (ADR-0602 default 120 and 4). A step-rate change stops
  a running sandbox first (`cmd:sim.stop`), in one transaction with the config change.
- Mass must be greater than 0 for a dynamic body; a static body shows "mass not used".

### Data source

- `qry:physics.describe` for the body set of the selected asset, `qry:physics.check` for the validation
  issues (the list with codes).
- `qry:sim.state` for the sandbox status line only; the sandbox controls are not in this panel.

### Controls

| Control | Command |
|---|---|
| Body kind, mass, gravity, material | `cmd:physics.body_set` `BodySetArgs { project, document, asset, node, body: PhysicsBody }`, where `body` is the whole body built from `qry:physics.describe` with the one field replaced (the body is a whole-value replacement, undoable). |
| `+ body` (empty state, and the context menu on the node) | `cmd:physics.body_set` for the selected node with `body` = a new `PhysicsBody` of kind Dynamic with the defaults of `physics/bodies.md` (`type:PhysicsBody`, section "Default"). `body_set` creates the body when the node has none and replaces it otherwise (`PhysicsReceipt::BodySet { node, replaced }` tells which; PHY, `physics/commands.md` §body_set), so no separate create command is used (DEF-UI-R1-337). |
| Collider kind and dimensions | `cmd:physics.collider_set` `ColliderSetArgs { collider, value }`; add and remove with `cmd:physics.collider_add`, `cmd:physics.collider_remove` |
| Constraint kind and values | `cmd:physics.constraint_set` `ConstraintSetArgs { constraint, value }`; add and remove with `cmd:physics.constraint_add`, `cmd:physics.constraint_remove` |
| Body remove | `cmd:physics.body_remove` `BodyRemoveArgs { node }` |
| Sim step rate, substeps | `cmd:sim.set_config` (with `cmd:sim.stop` in the same transaction when running) |

Each field commit is one envelope; a body or collider remove is one envelope.

### Selection

The node is `SelectionTarget::Node` (`selection.items`). The body row and the collider row select
`SelectionTarget::Body(Id<PhysicsBody>)` and `SelectionTarget::Collider(Id<Collider>)` through `selection.items`
(`frontend/interactions/selection-commands.md` §1). The constraint rows are
`SelectionTarget::Constraint(Id<Constraint>)` items of the same set. Commands on a constraint row act on the
`Constraint` items of `selection.items`. Light rows of the scene are `SceneObject` targets and are not in this panel (rulings-r1 R9.1).

### States

| State | Text |
|---|---|
| No physics | "This asset has no physics bodies. Add one with + body." |
| Check issues | The issue list (from `qry:physics.check`), each with code and a jump to the row |
| Sandbox running | Status "running" in the header; config fields are disabled except with the stop-and-change rule |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Add collider; Add constraint; Remove; Set body dynamic / static / kinematic; Jump to issue.

### Keyboard

Tree model for the body list; fields follow Tab order; Up and Down change mass by 0.1 kg (Shift 1 kg).

### Accessibility

Each body row's accessible name includes its kind and mass ("trunk, dynamic, 120.0 kilograms").

### Native and browser

Identical.

### REQ-UI-375 — Body list from query
- **Statement:** The panel lists bodies, their colliders and constraints in the order `qry:physics.describe` returns them.
- **Priority:** must

#### AC-UI-375.1 — Order
- **Criterion:** For an asset with 2 bodies, 3 colliders and 1 constraint, the rows equal the query order with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(panel_rows(asset_with(2, 3, 1))) == 6 and panel_rows(asset_with(2, 3, 1)) == physics_describe_order(asset_with(2, 3, 1))).
evidence := concrete.
```

#### AC-UI-375.2 — Add body on a node without one
- **Criterion:** With the empty state shown for a selected node without a body, `+ body` sends one `cmd:physics.body_set` whose `body.kind` is Dynamic and whose other fields equal the defaults of `physics/bodies.md`; the receipt reports `replaced = None` and the state becomes the body list of AC-UI-375.1.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [node_without_body(), empty_state_shown(), asset_with(2, 3, 1)].
do := [click("+ body")].
expect := [envelopes_sent == 1, envelope == cmd:physics.body_set(body(kind(Dynamic()), other_fields == physics_body_defaults())), receipt_replaced == None(), state_after == panel_rows(asset_with(2, 3, 1))].
```

### REQ-UI-376 — Step rate and substeps range
- **Statement:** Step rate accepts 30 to 1 000 Hz and substeps 1 to 16, and out-of-range values show `err:panel.invalid_number` without an envelope.
- **Priority:** must

#### AC-UI-376.1 — Range
- **Criterion:** 29 Hz, 1 001 Hz, 0 substeps and 17 substeps each send zero envelopes; 30, 1000, 1 and 16 are accepted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [config_fields()].
do := [enter_step_rate(29), enter_step_rate(1001), enter_substeps(0), enter_substeps(17), enter_step_rate(30), enter_step_rate(1000), enter_substeps(1), enter_substeps(16)].
expect := [envelopes_after(29) == 0, envelopes_after(1001) == 0, envelopes_after(0) == 0, envelopes_after(17) == 0, accepted(30) == true, accepted(1000) == true, accepted(1) == true, accepted(16) == true].
```

### REQ-UI-377 — Stop before config change
- **Statement:** A config change while the sandbox runs is one transaction that begins with `cmd:sim.stop`.
- **Priority:** must

#### AC-UI-377.1 — Transaction shape
- **Criterion:** Changing the step rate during a run sends one `txn.apply` envelope whose first command is `sim.stop` and whose second is `sim.set_config`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sandbox_running(), config_step_rate()].
do := [change_step_rate()].
expect := [envelopes_sent == 1, envelope_name == "txn.apply", txn_first == cmd:sim.stop(), txn_second == cmd:sim.set_config()].
```

### REQ-UI-378 — Mass rule
- **Statement:** A dynamic body requires mass greater than 0; the field shows `err:panel.invalid_number` for 0 and negative values.
- **Priority:** must

#### AC-UI-378.1 — Mass
- **Criterion:** Mass 0 and −1 are rejected with zero envelopes; 0.001 is accepted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dynamic_body("torso")].
do := [enter_mass(0.0), enter_mass(-1.0), enter_mass(0.001)].
expect := [envelopes_after(0.0) == 0, envelopes_after(-1.0) == 0, accepted(0.001) == true].
```

### REQ-UI-379 — Check issues shown
- **Statement:** Every issue of `qry:physics.check` is listed with its code and a jump action to its row.
- **Priority:** must

#### AC-UI-379.1 — Issue list
- **Criterion:** For a check result of 4 issues the panel lists 4 entries with codes and a jump action on each.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [check_result(issues(4))].
do := [open_panel("ui:panel.physics_params")].
expect := [issue_entries == 4, entries_have_codes == true, entries_have_jump_action == true].
```

### TEST-UI-375 — Body order
- **Verifies:** AC-UI-375.1, AC-UI-375.2
- **Method:** unit

### TEST-UI-376 — Ranges
- **Verifies:** AC-UI-376.1
- **Method:** ui-interaction

### TEST-UI-377 — Stop-and-change
- **Verifies:** AC-UI-377.1
- **Method:** integration

### TEST-UI-378 — Mass
- **Verifies:** AC-UI-378.1
- **Method:** ui-interaction

### TEST-UI-379 — Issue list
- **Verifies:** AC-UI-379.1
- **Method:** ui-interaction
