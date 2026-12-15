# Physics bodies

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-832 to REQ-UI-833. Bodies, colliders and constraints and their
commands are PHY's (`cmd:physics.body_set`, `cmd:physics.body_remove`, `cmd:physics.collider_add`,
`cmd:physics.collider_set`, `cmd:physics.collider_remove`; `qry:sim.bodies`, `qry:sim.body`, `qry:sim.colliders`). The
registry row `ui:panel.physics_bodies` is in `application-shell/panel-registry.md` §1. The per-parameter inspector of a
body is `physics-parameters.md` in this directory.

## Physics bodies panel (`ui:panel.physics_bodies`)

Lists the physics bodies of the active asset with their colliders, and adds, removes and edits them. Body and collider
rows are selections (`SelectionTarget` kinds Body and Collider, through `selection.items`). Live state of a running
simulation appears in the simulation panels, not here.

### Layout (px)

```
+-- Physics bodies -------------------------------- [+ body] [del] --+ 24
| Body            Node        Kind        Mass    Colliders          | 20
| torso           torso       dynamic     4.0 kg  1 capsule          | 20
|  +- torso_col   capsule r 0.12 m, h 0.5 m                          | 18
| head            head        dynamic     1.2 kg  1 sphere           | 20
| ground          —           static      —       1 box              | 20
+---------------------------------------------------------------------+
| 3 bodies · 3 colliders                                              | 20
+---------------------------------------------------------------------+
```

### Data source

- `qry:sim.bodies` is for the running state and is not used for the authored list. The authored list is the physics
  record of the asset (PHY), read as document state.
- `qry:sim.colliders` for the stable collider ids of the last build, used to label colliders in the list.
- `qry:physics.describe` for the kinds and limits offered by the body editor.

### Controls

| Control | Command |
|---|---|
| `+ body` | `cmd:physics.body_set` with a new body on the chosen node |
| Body fields (kind, mass, material) | `cmd:physics.body_set` with the whole body value |
| `del` on a body | `cmd:physics.body_remove` after confirmation |
| `+ collider` | `cmd:physics.collider_add` on the focused body's node or bone |
| Collider fields | `cmd:physics.collider_set` with the whole collider payload |
| `del` on a collider | `cmd:physics.collider_remove` |

### Selection

A body row selects the `Body` kind and a collider row selects the `Collider` kind, both through `cmd:selection.set` and
`selection.items` (common.md §5). Ctrl-click and Shift-click follow `common.md` §5 rule 2.

### States

| State | Text |
|---|---|
| No bodies | "No physics bodies. Use + body." |
| Node missing | "The body's node no longer exists. Remove the body or choose another node." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Add collider; Remove body; Remove collider; Show in skeleton hierarchy (for a body on a bone; local action `OpenPanel(Skeleton)`).

### Keyboard

Tree model: Right expands a body to its colliders; Enter opens the body editor; Delete removes the focused row after confirmation.

### Accessibility

Each row name reads the body or collider, its kind and its mass, for example "torso, dynamic, 4.0 kilograms, 1 collider".

### Native and browser

Identical.

### REQ-UI-832 — Body and collider edits are whole values
- **Statement:** Each body or collider field edit sends one command with the whole value of the body or collider; the list is never edited by any other command.
- **Priority:** must

#### AC-UI-832.1 — Envelope per edit
- **Criterion:** Changing a body's mass twice sends two `cmd:physics.body_set` envelopes, each with the whole body value, and the list shows the last mass, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [body("torso")].
do := [change_mass_twice("torso")].
expect := [envelopes_sent == 2, envelope_name_all == "physics.body_set", each_envelope_is_whole_body == true, list_mass_shown == last_mass_sent, differences == 0].
```

### REQ-UI-833 — Selection kinds
- **Statement:** Selecting a body or a collider row sends one `cmd:selection.set` whose items are the `Body` or `Collider` kind of that row.
- **Priority:** must

#### AC-UI-833.1 — Kinds
- **Criterion:** Selecting a body row sends one `cmd:selection.set` with one item of kind Body; selecting a collider row sends one with one item of kind Collider; zero envelopes for the keyboard focus moves between them.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [body_row(), collider_row()].
do := [select(body_row()), select(collider_row()), move_keyboard_focus_between_rows()].
expect := [body_selection_envelope == cmd:selection.set(items([Body()])), body_selection_item_count == 1, collider_selection_envelope == cmd:selection.set(items([Collider()])), collider_selection_item_count == 1, focus_move_envelopes == 0].
```

### TEST-UI-832 — Whole value edits
- **Verifies:** AC-UI-832.1
- **Method:** ui-interaction

### TEST-UI-833 — Selection kinds
- **Verifies:** AC-UI-833.1
- **Method:** ui-interaction
