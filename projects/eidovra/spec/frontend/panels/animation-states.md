# Animation states

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-806 to REQ-UI-807. The state machine, its transitions,
parameters and base class are ANI's (`animation/state-machine.md`, the `cmd:animstate.*` commands and
`qry:animstate.describe`). The registry row `ui:panel.animation_states` is in `application-shell/panel-registry.md` §1.

## Animation states panel (`ui:panel.animation_states`)

Edits the state machine of the active binding: its states, transitions, parameters and the base class. The panel draws
the graph as a list and a transition table; the graph layout is presentation and stores nothing except through the
presentation record rules of `common.md`.

### Layout (px)

```
+-- Animation states ---------------------------- [machine v] [+ state] [base] --+ 24
| States                       | Transitions                                    |
|  o Idle        (entry)       | Idle -> Walk   when speed > 0.1   [edit] [del] | 20
|  o Walk                      | Walk -> Idle   when speed <= 0.1  [edit] [del] | 20
| Parameters                   | Selected state: Walk  clip walk  speed 1.0     | 20
|  speed  float  0.00          | Cycle offset 0.00 s                            | 20
+------------------------------+------------------------------------------------+
```

### Data source

- `qry:animstate.describe` for the states, transitions, parameters and the base class of the machine.
- The machine list of the binding through the same describe result.

### Controls

| Control | Command |
|---|---|
| Machine menu: create, delete | `cmd:animstate.create`, `cmd:animstate.delete` |
| `+ state` | `cmd:animstate.add_state`; `del` on a state: `cmd:animstate.remove_state` (cascades its transitions) |
| State fields (clip, speed, cycle offset) | `cmd:animstate.set_state` with the whole state value |
| Entry state | `cmd:animstate.set_state` with the entry flag, through the state's context menu |
| Transition edit | `cmd:animstate.set_transition` (create or replace) |
| Transition delete | `cmd:animstate.remove_transition` |
| Parameter add, remove | `cmd:animstate.add_param`, `cmd:animstate.remove_param` |
| Parameter value (runtime preview) | `cmd:animstate.set_param` |
| Base class toggle | `cmd:animstate.set_base` and `cmd:animstate.clear_base` |

### Selection

The focused state and the focused transition are panel-local focus. Neither is a `SelectionTarget`.

### States

| State | Text |
|---|---|
| No machine | "No state machine. Use Machine > Create." |
| No states | "The machine has no states." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

On a state: Set as entry; Delete; Duplicate. On a transition: Edit; Delete.

### Keyboard

The state list and transition table are listboxes. Enter opens the field editor of the focused row; Delete removes the
focused row after the confirmation the owner requires for cascades.

### Accessibility

Each state row names the state, whether it is the entry and the clip it plays. Each transition row names both states and
the condition.

### Native and browser

Identical.

### REQ-UI-806 — Describe is the only read
- **Statement:** The panel reads the machine only through `qry:animstate.describe`, and each edit sends its one `cmd:animstate` command.
- **Priority:** must

#### AC-UI-806.1 — One command per edit
- **Criterion:** Setting the clip of one state sends one `cmd:animstate.set_state`; renaming nothing, the panel sends zero other envelopes over 20 edits of the fixture machine.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("animation-state-machine"), panel("ui:panel.animation_states"), clip_edits(20)].
do := [repeat(20, set_clip_of_state())].
expect := [set_state_envelopes_per_edit == 1, set_state_envelopes_total == 20, other_envelopes == 0].
```

### REQ-UI-807 — Cascade warning
- **Statement:** Removing a state shows the number of transitions it removes before the command is sent.
- **Priority:** must

#### AC-UI-807.1 — Count shown
- **Criterion:** Removing a state with two incoming and one outgoing transition shows "Removes 3 transitions" and sends nothing until confirmed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [state_with_incoming_transitions(2), outgoing_transitions(1)].
do := [click(remove_state()), observe_confirmation_text(), confirm()].
expect := [confirmation_text == "Removes 3 transitions", envelopes_before_confirm == 0].
```

### TEST-UI-806 — One command per edit
- **Verifies:** AC-UI-806.1
- **Method:** ui-interaction

### TEST-UI-807 — Cascade count
- **Verifies:** AC-UI-807.1
- **Method:** ui-interaction
