# Generation parameters

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-340 to REQ-UI-344.

## ui:panel.generation_params — Generation parameters

Shows the parameters, seed and version of one generator instance (SYN `GeneratorInstance`), with the
parameter values the instance overrides and the defaults of its generator version. It is where the
user changes a procedural result and re-runs it.

### Layout (px)

```
+-- Generation: oak_tree_17 (generator tree_branch v3) ----------------------- [reset] --+ 24
| Seed        [ 4201        ] [ dice ]                                                     | 24
| Version     [ v3 (latest) v ]   v2 available: 1 difference                              | 24
| ----------------------------------------------------------------------------------------- |
| Trunk height     [  4.80 ] m     default 4.00     overridden   [reset]                    | 24
| Branch count     [  5    ]       default 5         -                                     | 24
| Leaf density     [ 0.62  ]       default 0.50     overridden   [reset]                    | 24
| ----------------------------------------------------------------------------------------- |
| Status: generated, derived key 9f3c…, 412 entities (last output)                          | 20
+-------------------------------------------------------------------------------------------+
```

- Label column 120 px (`LABEL_W`); value field flexible, minimum 96 px; row 24 px (`PROP_ROW_H`).
- Units shown after the field in 12 px text (`m`, `deg`, `%`).
- The status line shows the entity count of the last output (`qry:generator.output`, field `entity_count`). It shows no
  duration: no query of the owners carries one, and the core reads no clock (`contracts.md` §8, §2 rule 5). A run
  duration, when wanted, is a job receipt field of PERF and not part of this panel.

### Data source

- `qry:generator.get` for the version, its parameter declarations and defaults. The panel reads the declarations of the
  pinned version and, for the version drop-down and its difference count, of each other version (`qry:generator.get`
  with the version parameter).
- `qry:generator.status` for the instance's run state (current, stale, running, failed).
- `qry:generator.output` for the last output summary (`entity_count`, the derived key); the output itself is
  shown in the viewport.
- `qry:generator.inspect` is not used here; it belongs to the graph editor.

### Controls

| Control | Action | Command and payload |
|---|---|---|
| Seed field | Set the seed (u64 decimal) | `cmd:generator.instance_set_seed` `{ document, instance, seed }` |
| Dice button | Set a new seed drawn from OS entropy at the boundary, then sent as data | `cmd:generator.instance_set_seed` as above |
| Version drop-down | Choose the version the instance uses (see the version rule below) | `cmd:generator.instance_set_version` `InstanceSetVersion { document, instance, version }` |
| Parameter field commit | Override the value | `cmd:generator.instance_set_params` `InstanceSetParams { document, instance, set: { key: value }, unset: [] }` |
| Parameter reset | Remove the override (the value returns to the default) | `cmd:generator.instance_set_params` `set: {}`, `unset: [key]` |
| Reset (header) | Clear all overrides | `cmd:generator.instance_set_params` `set: {}`, `unset: [every overridden key]`; no command when there is no override |
| Re-run | Evaluate again | `cmd:generator.evaluate` (job) |

A parameter is never sent with its default value to mean "reset": a value equal to the default that is set is an
override, and a reset is `unset` (SYN `cmd:generator.instance_set_params`, `unset` "returns to their default"). The panel
never sends a key in both `set` and `unset`.

Parameter values are validated by SYN's parameter types; the field shows the rule's message when the
command returns `err:generator.param_out_of_range`, and the stored value is unchanged.

#### Version rule (DEF-UI-R1-307)

- **Difference count.** For the pinned version `v` and the chosen version `t`, the declarations are compared by name:
  `added` = names declared in `t` and not in `v`; `removed` = names declared in `v` and not in `t`; `changed` = names
  declared in both whose declared default differs. The count shown is `|added| + |removed| + |changed|`. The status text
  is "v2 available: N differences" (N the count, with "difference" when N = 1). Type or range changes of a declaration
  are not counted and are shown only in the parameter rows.
- **Orphaned overrides.** An override whose key is not a declaration of `t` is handled by the migration blocks of
  `instances-and-versioning.md` §4. A `Drop` operation removes it. An orphan without a `Drop` makes `t` invalid for the
  instance, so SYN returns `err:generator.migration_invalid` (`rule` and `block` in details) and the instance is unchanged.
- **Procedure of a version change.** The panel first sends `cmd:generator.instance_set_version` with
  `ExecutionMode::DryRun`. On success it sends the same command with `ExecutionMode::Execute` (one envelope, one history
  entry; the migration blocks apply). On `err:generator.migration_invalid` it shows the error line (`common.md` §8) and
  a dialog with two choices: Cancel (sends nothing) and "Remove N orphaned overrides and switch" (sends one
  `cmd:txn.apply` whose items are `cmd:generator.instance_set_params` with `unset` = the orphaned keys, then
  `cmd:generator.instance_set_version`). The transaction is one history entry.
- **Display of orphans** when `t` is not pinned: orphaned overrides are shown in a separate group "Not in version t"
  with the note "removed when switching", so the user sees them before switching.

### Conflicts section

Below the parameter rows, the Conflicts section lists the conflicts of the active document, from `qry:conflict.list { project, document, layer: None }` (EDIT, `editor/non-destructive/conflicts-commands.md`). Each row shows the conflict's kind, its entry and its `candidate_count`, and an acknowledged mark; the section is omitted when the list is empty. The controls act on the focused conflict row, which is panel-local focus; the panel writes no selection.

| Control | Shown when | Command |
|---|---|---|
| `ui:control.generation_params.conflict_keep` (button `Keep`) | every row | `cmd:conflict.keep { project, document, conflict }` |
| `ui:control.generation_params.conflict_reanchor` (candidate list, one thumbnail per candidate anchor) | the row has candidates; the list is empty and the control absent otherwise | `cmd:conflict.reanchor { project, document, conflict, candidate }` |
| `ui:control.generation_params.conflict_discard` (button `Discard`, behind a `Confirm` modal, destructive, non-default) | every row | `cmd:conflict.discard { project, document, conflict }` |
| `ui:control.generation_params.conflict_bake` (button `Bake`) | the row's `ConflictSummary.bakeable` is true (the parked and stretched kinds EDIT names bakeable) | `cmd:conflict.bake { project, document, conflict }` |

The four controls are defined in `application-shell/panel-registry-edit-controls.md` §3 and are cited here by their identifiers. Keyboard operations are those of that file. `cmd:conflict.reconcile` has no control in this panel; it runs automatically after each relevant transition.

### Selection

The panel shows the instance of the primary selection (the primary item of `SelectionSet`, `frontend/interactions/selection-commands.md`
§1): a `SelectionTarget::Node` of a generated node, or a `SceneObject` instance. Selecting no generated item shows the
Not applicable state.

### States

| State | Text |
|---|---|
| No generated item selected | "Select a generated node or scene object." |
| Instance with no parameters | "This generator has no parameters." |
| Stale output | Status line reads "stale: inputs changed, run again" with the Re-run button emphasized |
| Running | Status line shows the job's progress from `qry:job.get` as a percent |
| Failed | `generator.<code> — message` with Retry |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Reset parameter | `cmd:generator.instance_set_params` with `unset: [key]` | the field has an override |
| Reset all | `cmd:generator.instance_set_params` with `unset:` every overridden key | any override |
| Copy seed | local action `CopyText` of the decimal seed (`common.md` §6); sends no envelope | always |
| Re-run | `cmd:generator.evaluate` | instance selected |

### Keyboard

Tab moves between fields in declaration order. Enter commits; Escape restores. Ctrl+Enter re-runs. Up and
Down on a numeric field change the value by one step (`step` from the parameter declaration).

### Accessibility

Each field's accessible name is the parameter name with unit and default ("Trunk height, metres, default 4.00").
An overridden value is announced as "overridden".

### Native and browser

Identical. The Dice button uses OS entropy only at the boundary (contracts §12); the browser uses
`crypto.getRandomValues` at the boundary, the same rule.

### REQ-UI-340 — Parameter rows
- **Statement:** The panel lists every parameter declared by the instance's generator version in declaration order, with its value, default and override state.
- **Priority:** must

#### AC-UI-340.1 — Rows match declarations
- **Criterion:** For a version with 7 parameters of which 2 are overridden, the panel shows 7 rows in declaration order with 2 `overridden` markers and zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.parameter_rows(ui.version_params(7, 2))) == 7 and array.len(ui.overridden_markers(ui.version_params(7, 2))) == 2 and ui.parameter_rows(ui.version_params(7, 2)) == ui.declared_params(ui.version_params(7, 2))).
evidence := concrete.
```

### REQ-UI-341 — One command per change
- **Statement:** Each committed field change sends one `cmd:generator.instance_set_params` whose `set` holds only the changed key and whose `unset` is empty; a parameter reset sends `unset` with that key; the header reset sends `unset` with every overridden key and an empty `set`.
- **Priority:** must

#### AC-UI-341.1 — Payload fields
- **Criterion:** Changing Leaf density to 0.62 sends one envelope with `set = { leaf_density: 0.62 }` and `unset = []`; a reset of Leaf density sends `set = {}` and `unset = [leaf_density]`; the header reset of an instance with 2 overrides sends one envelope with `set = {}` and `unset` of exactly those 2 keys. Zero other fields in any case.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.generation_params"), instance_with_overrides(2), field("leaf_density")].
do := [commit_value("leaf_density", 0.62), reset_field("leaf_density"), reset_header()].
expect := [envelope_1_set == set(leaf_density(0.62)), envelope_1_unset == [], envelope_2_set == set(), envelope_2_unset == ["leaf_density"], envelope_3_set == set(), envelope_3_unset_count == 2, other_fields_sent == 0].
```

### REQ-UI-342 — Seed and version commands
- **Statement:** The seed field and the dice button send `cmd:generator.instance_set_seed`, and the version drop-down sends `cmd:generator.instance_set_version` (after its dry run, § Version rule); no other command is sent by these controls.
- **Priority:** must

#### AC-UI-342.1 — Command identity and version payload
- **Criterion:** Each control of the table sends only the command named in its row, verified by the envelope kind for 100 activations per control. A version change to a version with one added and no removed declarations sends a `DryRun` envelope and then an `Execute` envelope, both `cmd:generator.instance_set_version` with `version` set to the chosen number.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [controls(seed_field, dice_button, version_drop_down), activations(100), version_change(added(1), removed(0))].
do := [activate_each_control(100), change_version(chosen_version)].
expect := [envelope_kind_matches_row == true, dry_run_envelope == cmd:generator.instance_set_version(DryRun(), version(chosen_version)), execute_envelope == cmd:generator.instance_set_version(Execute(), version(chosen_version)), envelope_order == [DryRun(), Execute()]].
```

#### AC-UI-342.2 — Orphaned override refusal
- **Criterion:** An instance with the override `old_width = 2` switched to a version that does not declare `old_width` and has no `Drop` block for it: the dry run returns `err:generator.migration_invalid`; the panel shows the error line with `generator.migration_invalid`, the status text "v2 available: 1 difference" is unchanged, and the instance's stored version and overrides are unchanged. Choosing "Remove 1 orphaned override and switch" sends one `cmd:txn.apply` containing `cmd:generator.instance_set_params` with `unset = [old_width]` and `cmd:generator.instance_set_version`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [instance(overrides([("old_width", 2)])), version_without_declaration("old_width", no_drop_block), status_text("v2 available: 1 difference")].
do := [change_version(v2), choose("Remove 1 orphaned override and switch")].
expect := [dry_run_result == Err("generator.migration_invalid"), error_line == "generator.migration_invalid", status_text_after == "v2 available: 1 difference", stored_version_after == stored_version_before, stored_overrides_after == stored_overrides_before, txn_apply_items == [cmd:generator.instance_set_params(set(), unset(["old_width"])), cmd:generator.instance_set_version(version(v2))]].
```

#### AC-UI-342.3 — Difference count rule
- **Criterion:** Versions v2 and v3 with declarations {a: default 1, b: default 2} and {a: default 1, b: default 5, c: default 0}: the count is 2 (one added `c`, one changed default `b`); the text reads "v3 available: 2 differences".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.difference_count([ui.declaration("a", 1), ui.declaration("b", 2)], [ui.declaration("a", 1), ui.declaration("b", 5), ui.declaration("c", 0)]) == 2 and ui.version_status_text(3, 2) == "v3 available: 2 differences").
evidence := concrete.
```

### REQ-UI-343 — Stale and failed states
- **Statement:** The status line shows stale after an input change, running with a percent during evaluation, and failed with the error code.
- **Priority:** must

#### AC-UI-343.1 — Status transitions
- **Criterion:** The status line equals `qry:generator.status` after every change of 50 scripted inputs, with zero mismatches. The status line contains no duration.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scripted_inputs(50)].
do := [apply_each_input()].
expect := [status_line_mismatches == 0, status_line_contains_duration == false].
```

### REQ-UI-344 — Numeric step keys
- **Statement:** Up and Down change a numeric field by its declared step and clamp to the declared range.
- **Priority:** must

#### AC-UI-344.1 — Step and clamp
- **Criterion:** With step 0.25 and range [0, 10], 50 presses of Up from 9.9 end at 10.0 and send one envelope per press that changes the value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field(step(0.25), range(0.0, 10.0), value(9.9))].
do := [press("Up", 50)].
expect := [final_value == 10.0, envelopes_sent == count_changing_presses(50)].
```

### TEST-UI-340 — Parameter rows
- **Verifies:** AC-UI-340.1
- **Method:** unit

### TEST-UI-341 — Single-key edits
- **Verifies:** AC-UI-341.1
- **Method:** ui-interaction

### TEST-UI-342 — Seed and version commands
- **Verifies:** AC-UI-342.1, AC-UI-342.2, AC-UI-342.3
- **Method:** ui-interaction

### TEST-UI-343 — Status transitions
- **Verifies:** AC-UI-343.1
- **Method:** integration

### TEST-UI-344 — Step and clamp
- **Verifies:** AC-UI-344.1
- **Method:** ui-interaction
