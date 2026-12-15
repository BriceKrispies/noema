# Variation set

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-852 to REQ-UI-853. Variation sets, their members and the materialize
command are the generation area's (`cmd:variation.materialize`; `qry:variation.get`, `qry:variation.members`,
`qry:variation.member`). The registry row `ui:panel.variation_set` is in `application-shell/panel-registry.md` §1. The
definition of a set is in `variations.md` in this directory.

## Variation set panel (`ui:panel.variation_set`)

Shows the members of the focused variation set, one card per member with its seed and its key parameters, and turns chosen
members into generator instances in the document. Members are read from the set's evaluation; the panel does not evaluate
generators itself.

### Layout (px)

```
+-- Variation set: trunks (6 members) ---------------- [materialize 2] --+ 24
| [ card ] [ card ] [ card ] [ card ] [ card ] [ card ]                  | 96
| seed 1042   height 6.2   taper 0.41     [x] include                    | 20
| seed 1043   height 4.8   taper 0.36     [ ] include                    | 20
+-----------------------------------------------------------------------+
| 2 of 6 members chosen · materialize creates 2 instances                | 20
+-----------------------------------------------------------------------+
```

- Cards are 96 × 96 px thumbnails rendered by the canonical renderer (`qry:render.cache_status` tells whether a thumbnail is
  stored).

### Data source

- `qry:variation.get` for the set's definition and the member count.
- `qry:variation.members` for the members in set order, and `qry:variation.member` for one member's parameters.

### Controls

| Control | Command |
|---|---|
| Include checkbox (per member) | Local; the checked members are the draft of the Materialize form |
| Materialize | `cmd:variation.materialize` with the chosen members, after confirmation that states the instance count |

### Selection

The checked members are a draft of the Materialize form, held like an uncommitted field draft (`common.md` §4.3): a set of member
positions, discarded when the panel closes. It is not a selection of domain entities and is not written to `selection.items`.

### States

| State | Text |
|---|---|
| No members | "The set has no members. Generate members in the variations panel." |
| No member chosen | Materialize disabled with the reason "Choose at least one member" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Include; Exclude; Copy seed; Materialize chosen members.

### Keyboard

Grid model for cards; Space toggles the include checkbox of the focused card; Enter materializes when enabled.

### Accessibility

Each card name reads its seed and key parameters, and whether it is included.

### Native and browser

Identical.

### REQ-UI-852 — Chosen members only
- **Statement:** Materialize sends one `cmd:variation.materialize` with exactly the chosen members, in set order.
- **Priority:** must

#### AC-UI-852.1 — Members sent
- **Criterion:** Choosing members 2, 4 and 5 of six and confirming sends one `cmd:variation.materialize` naming those three members in set order, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [variation_set("trunks", members(6))].
do := [choose_members([2, 4, 5]), confirm()].
expect := [envelopes_sent == 1, envelope == cmd:variation.materialize(members([2, 4, 5]))].
```

### REQ-UI-853 — Confirmation states the count
- **Statement:** The confirmation before Materialize states the number of instances it creates; Cancel sends nothing.
- **Priority:** must

#### AC-UI-853.1 — Count in confirmation
- **Criterion:** With two chosen members the confirmation reads "Create 2 instances?"; Cancel sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [variation_set("trunks", members(6)), chosen_members(2)].
do := [click("materialize 2"), click("Cancel")].
expect := [confirmation_text == "Create 2 instances?", envelopes_sent == 0].
```

### TEST-UI-852 — Members sent
- **Verifies:** AC-UI-852.1
- **Method:** integration

### TEST-UI-853 — Confirmation
- **Verifies:** AC-UI-853.1
- **Method:** ui-interaction
