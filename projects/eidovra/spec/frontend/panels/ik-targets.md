# IK targets

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-370 to REQ-UI-374.

## ui:panel.ik_targets — IK targets

Lists the IK chains of the active skeleton (RIG `IkChain`), their targets (`IkTarget`), pole targets
(`PoleTarget`) and ground contact points (`ContactPoint`), and edits their parameters. The solver is
two-bone analytic or FABRIK with limits (ADR-0551). Dragging a target in the viewport is the viewport's
tool; this panel edits the numbers and the membership.

### Layout (px)

```
+-- IK: fox_creature -------------------------------------------------------- [+ chain] --+ 24
| v fore_R         solver FABRIK   bones 3   weight 1.00    target (0.42, 0.00, 0.10)        | 20
|      target rest [ 0.42 ] [ 0.00 ] [ 0.10 ] m                                             | 24
|      target pose [ 0.40 ] [ 0.02 ] [ 0.10 ] m   reached                                   | 24
|      pole        [ none v ]                                                              | 24
|      contact     [ ground_contact_R ]  active   [ ] enable                                | 24
| > hind_L         solver two-bone  bones 2   weight 0.80                                    | 20
+-------------------------------------------------------------------------------------------+
| 2 chains · 1 target out of reach                                                           | 20
+-------------------------------------------------------------------------------------------+
```

- Chain row 20 px; expanded properties 24 px each.
- The rest row is labelled "rest" and the pose row "pose" (REQ-UI-371). The pose row shows "reached" or "not reached" from
  `qry:pose.session`.
- "Out of reach" is the query's flag (`qry:rig.evaluate`), shown as a warning bar and the footer count.

### Data source

- `qry:rig.evaluate` for chains, targets, reach flags.
- `qry:rig.validate` for chain warnings (zero-length chains, pole coincident with the root).
- `qry:pose.session` for the current pose's target-reached flag (live feedback).
- The active skeleton is the skeleton of the selected node (the skeleton hierarchy panel names it).

### Controls

Each chain field command replaces only the named fields through `ChainPatch` (RIG `type:ChainPatch`, all fields
`Option`), so the panel sends exactly the field it edits.

| Control | Command and payload |
|---|---|
| `+ chain` | `cmd:ik.chain_create` for the selected bones, which must be two bones or three bones in a line. The panel supplies: `name` = `"ik_"` + the last selected bone's name (`RigName`; on `err:ik.name_taken` the field shows the error and the user renames); `bones` = the selected bones in chain order (root first); `solver` = `TwoBone` for two bones, `Fabrik` for three; `target` = the rest target at the tail of the last bone at its rest pose; `pole` = `None`; `weight` = 1.0; `iterations` = 10; `tolerance` = 1e-4 m. The panel shows the selection as a rest-pose chain and does not send a pose target |
| Solver drop-down | `cmd:ik.chain_update` with `patch: ChainPatch { solver: Some(s), .. }`. `TwoBone` is disabled with the reason "Two-bone needs exactly two bones" when the chain has three; a refused change shows the `err:ik.chain_invalid` line (`common.md` §8) |
| Weight field | `cmd:ik.chain_update` with `patch: ChainPatch { weight: Some(w), .. }` (0.0 to 1.0) |
| Rest target fields (x, y, z) | `cmd:ik.chain_update` with `patch: ChainPatch { target: Some(IkTarget::Rest(p)), .. }`, the rig rest target (rig data, undoable) |
| Pose target fields (x, y, z) | `cmd:pose.set_ik_target` `{ document, asset, node, chain, state: IkTargetState }` with the pose position (session data, not undoable; the pose is session state of `contracts.md` §3) |
| Pole drop-down | `cmd:ik.chain_update` with `patch: ChainPatch { pole: FieldPatch::Set(p) or FieldPatch::Clear, .. }` |
| Contact drop-down, enable | `cmd:ik.contact_set`, `cmd:ik.contact_remove` (RIG) |
| Context > Remove chain | `cmd:ik.chain_remove` |

Pose targets are part of the current pose (session), not the rig; setting them is not undoable (contracts §3).
Rest targets are part of the rig and are undoable. The panel labels each field "pose" or "rest" to show which.

### Selection

- Chain rows select the chain through `selection.items` as `SelectionTarget::Chain(Id<IkChain>)`
  (`frontend/interactions/selection-commands.md` §1), with the gestures of `common.md` §5 rule 2.
- Bones of the chain are shown in the skeleton panel as members; their selection is the bone's (`selection.items`,
  kind `Bone`).

### States

| State | Text |
|---|---|
| No chains | "No IK chains. Select two or three bones in a line and use + chain." |
| Target unreachable | Warning bar and footer count |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Remove chain (`cmd:ik.chain_remove`, confirmed per REQ-UI-374); Set target to selected bone (`cmd:ik.chain_update` with
`patch: ChainPatch { target: Some(IkTarget::Rest(bone_tail)), .. }`); Clear pose target (`cmd:pose.reset` for the chain's
bones); Show reach (`LocalAction::ToggleShowReach`, `PanelLocalState::show_reach`, view only).

### Keyboard

Tree model. Enter on a chain expands it; Tab moves through the properties; Up and Down change a target
coordinate by 0.01 m (Shift 0.1 m).

### Accessibility

Tree role; "out of reach" is in the row's accessible name.

### Native and browser

Identical.

### REQ-UI-370 — Chain list from query
- **Statement:** The panel lists the chains of `qry:rig.evaluate` with their solver, bone count and weight.
- **Priority:** must

#### AC-UI-370.1 — Chain row content
- **Criterion:** For 2 chains (FABRIK 3 bones weight 1.00; two-bone 2 bones weight 0.80) the rows show exactly those values, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(rows_shown(two_chains()) == [chain_row(Fabrik(), 3, 1.0), chain_row(TwoBone(), 2, 0.8)]).
evidence := concrete.
```

### REQ-UI-371 — Pose and rest are labelled and routed
- **Statement:** Each target field is labelled "pose" or "rest" and sends the command of its class (`cmd:pose.set_ik_target` for pose, `cmd:ik.chain_update` with `patch.target` for rest).
- **Priority:** must

#### AC-UI-371.1 — Routing
- **Criterion:** Editing a pose target sends one `pose.set_ik_target` envelope and no `ik.chain_update`; editing a rest target sends one `ik.chain_update` whose patch has only `target` set, and no `pose.set_ik_target`; zero mismatches over 40 edits.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [chain(), edits(40)].
do := [edit_each_target_field(40)].
expect := [pose_edit_envelopes == [cmd:pose.set_ik_target], pose_edit_chain_update_count == 0, rest_edit_envelopes == [cmd:ik.chain_update(patch_fields_set(["target"]))], rest_edit_pose_count == 0, mismatches == 0].
```

### REQ-UI-372 — Weight range
- **Statement:** The weight field accepts [0.0, 1.0] and shows `err:panel.invalid_number` outside it.
- **Priority:** must

#### AC-UI-372.1 — Clamp by rejection
- **Criterion:** 1.01 and −0.01 are rejected with zero envelopes; 0.0 and 1.0 are accepted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [weight_field()].
do := [enter_weight(1.01), enter_weight(-0.01), enter_weight(0.0), enter_weight(1.0)].
expect := [envelopes_after(1.01) == 0, envelopes_after(-0.01) == 0, accepted(0.0) == true, accepted(1.0) == true].
```

### REQ-UI-373 — Reach flag
- **Statement:** A target flagged out of reach shows the warning bar and counts in the footer.
- **Priority:** must

#### AC-UI-373.1 — Footer count
- **Criterion:** With 3 out-of-reach targets the footer reads "3 targets out of reach".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [chains_with_out_of_reach(3)].
do := [open_panel("ui:panel.ik_targets")].
expect := [footer_text == "3 targets out of reach"].
```

### REQ-UI-374 — Remove chain with confirmation
- **Statement:** Remove chain sends `cmd:ik.chain_remove` only after the confirmation of the shell.
- **Priority:** must

#### AC-UI-374.1 — Confirmation gate
- **Criterion:** Removing a chain with Cancel sends zero envelopes; with OK sends one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [chain(), confirmation_dialog()].
do := [remove_chain(), choose("Cancel"), remove_chain(), choose("OK")].
expect := [envelopes_after_cancel == 0, envelopes_after_ok == 1].
```

#### AC-UI-374.2 — Chain creation defaults
- **Criterion:** Selecting bones `upper_arm`, `fore_R`, `hand_R` in that order and using + chain sends one `cmd:ik.chain_create` with `name = "ik_hand_R"`, `bones` in that order, `solver = Fabrik`, `pole = None`, `weight = 1.0`, `iterations = 10`, `tolerance = 0.0001`; with two bones the solver is `TwoBone`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [selection(["upper_arm", "fore_R", "hand_R"]), selection_two_bones(2)].
do := [click("+ chain")].
expect := [envelopes_sent == 1, envelope == cmd:ik.chain_create(name("ik_hand_R"), bones(["upper_arm", "fore_R", "hand_R"]), solver(Fabrik()), pole(None()), weight(1.0), iterations(10), tolerance(0.0001)), two_bone_selection_solver == TwoBone()].
```

### TEST-UI-370 — Chain rows
- **Verifies:** AC-UI-370.1
- **Method:** unit

### TEST-UI-371 — Routing
- **Verifies:** AC-UI-371.1
- **Method:** ui-interaction

### TEST-UI-372 — Weight range
- **Verifies:** AC-UI-372.1
- **Method:** ui-interaction

### TEST-UI-373 — Reach count
- **Verifies:** AC-UI-373.1
- **Method:** ui-interaction

### TEST-UI-374 — Confirmation gate and creation defaults
- **Verifies:** AC-UI-374.1, AC-UI-374.2
- **Method:** ui-interaction
