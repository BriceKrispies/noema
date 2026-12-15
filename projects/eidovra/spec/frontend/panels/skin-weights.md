# Skin weights

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-846 to REQ-UI-847. Skin weights, their automatic computation and the
vertex remap are RIG's (`cmd:skin.set_weights`, `cmd:skin.auto_weights`, `cmd:skin.remap_vertices`; `qry:skin.deform`,
`qry:rig.validate`). RIG's rule for more than four influences applies (rulings-r1 R6.8). The registry row
`ui:panel.skin_weights` is in `application-shell/panel-registry.md` §1.

## Skin weights panel (`ui:panel.skin_weights`)

Shows the bone influences of the focused vertices on the mesh, lets the user paint or type weights, and computes automatic
weights from the mesh and the skeleton. The panel checks what it sends in the owner's terms: weights per vertex sum to one,
and a vertex carries at most four influences.

### Layout (px)

```
+-- Skin weights ------------------------------- [auto] [normalize] --+ 24
| Vertex 1042 (3 influences)                                         | 20
| Bone        Weight                                                 | 20
| spine_01    0.55  [=====-----]                                     | 20
| spine_02    0.30  [===-------]                                     | 20
| upper_arm_l 0.15  [==--------]                                     | 20
| [ + influence ]                                  total 1.00 ok     | 24
+--------------------------------------------------------------------+
```

- The total line reads "ok" when the weights sum to one within the owner's stated tolerance, and "not normalised" otherwise.

### Data source

- `qry:skin.deform` for the deformed pose of the focused skin, used by the preview.
- `qry:rig.validate` for the validation of the skeleton binding the skin uses.

### Controls

| Control | Command |
|---|---|
| Weight fields for the focused vertices | `cmd:skin.set_weights` with the whole influence list of each vertex |
| Auto | `cmd:skin.auto_weights` for the selected vertices (or the whole mesh when none are selected) (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Normalize | `cmd:skin.set_weights` with the normalized influence list |
| Add influence | Opens the bone list; sends `cmd:skin.set_weights` once the bone is chosen |

### Selection

The skinned node is selected as a `Node` kind through `selection.items`. The focused vertices are panel-local focus, and the
panel reads the selection through `qry:selection.get`. The bone list follows the focused bone of the skeleton hierarchy.

### States

| State | Text |
|---|---|
| No skin | "This mesh has no skin. Auto creates weights from the skeleton." |
| More than four influences | "A vertex can carry at most four influences. Remove one before applying." |
| Validation failed | The message of `qry:rig.validate`, with the bone named |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Add influence; Remove influence; Normalize; Copy vertex weights.

### Keyboard

Tab moves through the weight rows; Up and Down change the focused weight by 0.01 and send one `cmd:skin.set_weights` on Enter.

### Accessibility

Each weight row name reads the bone and its weight to two decimals, for example "spine_01, 0.55".

### Native and browser

Identical.

### REQ-UI-846 — Four influences at most
- **Statement:** A weight list with more than four influences is not sent; the panel shows the refusal text and sends nothing.
- **Priority:** must

#### AC-UI-846.1 — Refusal without envelope
- **Criterion:** Adding a fifth influence to a vertex with four sends zero envelopes and shows the text of the state table; adding it after removing one sends one `cmd:skin.set_weights` with four influences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [vertex_with_influences(4)].
do := [add_influence(5), remove_influence(1), add_influence(5)].
expect := [envelopes_after_fifth == 0, refusal_text == "A vertex can carry at most four influences. Remove one before applying.", envelopes_after_readd == 1, envelope == cmd:skin.set_weights(influences(4))].
```

### REQ-UI-847 — Sums shown as the owner states
- **Statement:** The total line reads "ok" when the weights sum to one within the owner's tolerance, and "not normalised" otherwise; it never changes the weights.
- **Priority:** must

#### AC-UI-847.1 — Total line
- **Criterion:** For weights 0.55, 0.30 and 0.15, the total line reads "ok"; for 0.55, 0.30 and 0.20 it reads "not normalised"; neither case sends a command, with zero envelopes over both.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(total_line(weights([0.55, 0.30, 0.15])) == "ok" and total_line(weights([0.55, 0.30, 0.20])) == "not normalised" and envelopes_for_total_line(weights([0.55, 0.30, 0.15])) == 0 and envelopes_for_total_line(weights([0.55, 0.30, 0.20])) == 0).
evidence := concrete.
```

### TEST-UI-846 — Four influence limit
- **Verifies:** AC-UI-846.1
- **Method:** ui-interaction

### TEST-UI-847 — Total line
- **Verifies:** AC-UI-847.1
- **Method:** unit
