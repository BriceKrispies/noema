# Animation layers

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-804 to REQ-UI-805. Layer records, their ordering and the
layer commands are ANI's (`animation/clip-commands.md`, `cmd:anim.layer_add`, `cmd:anim.layer_remove`,
`cmd:anim.layer_reorder`, `cmd:anim.layer_set`). The registry row `ui:panel.animation_layers` is in
`application-shell/panel-registry.md` §1.

## Animation layers panel (`ui:panel.animation_layers`)

Shows the layer stack of the active animation binding. Layers are blended in index order (ANI). The panel adds,
removes, reorders and edits layers; it never blends them itself.

### Layout (px)

```
+-- Animation layers ------------------------- [+ add v] [del] [up] [down] --+ 24
| #  Name         Source         Weight  Mask        Mode     On            | 20
| 0  Base         clip walk      1.00    all         replace  [x]           | 20
| 1  Breathe      clip idle      0.40    spine       add      [x]           | 20
+-----------------------------------------------------------------------------+
| 2 layers · playback at 0.42 s                                               | 20
+-----------------------------------------------------------------------------+
```

- Name column 120 px; weight shown to two decimals; the stack fills the panel.

### Data source

- The layer rows of the active `AnimationBinding` (ANI), read as document state.
- `qry:anim.playback` for the playhead time in the footer.

### Controls

| Control | Command |
|---|---|
| `+ add` | `cmd:anim.layer_add` with the source chosen from the clips of the document |
| `del` | `cmd:anim.layer_remove` for the focused layer |
| `up`, `down` | `cmd:anim.layer_reorder` with the new index; disabled at the ends of the stack |
| Weight, mode, mask, enable | `cmd:anim.layer_set` with the whole layer value |

Layer rows are edited as whole values; each edit sends one `cmd:anim.layer_set`.

### Selection

The focused row is panel-local focus (`common.md` §5). Animation layers are not `SelectionTarget` kinds, and the panel
writes no selection.

### States

| State | Text |
|---|---|
| No binding | "This asset has no animation. Add a clip to start one." |
| No layers | "No layers. Use + add." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Move up; Move down; Duplicate (`cmd:anim.layer_add` with the same source); Remove.

### Keyboard

Listbox model; Alt+Up and Alt+Down send one `cmd:anim.layer_reorder` per press; Delete removes the focused layer after
confirmation.

### Accessibility

Each row name reads the index, name, source and weight, for example "1, Breathe, clip idle, weight 0.40".

### Native and browser

Identical.

### REQ-UI-804 — Rows in index order
- **Statement:** The stack shows the layers of the binding in index order, with the index, name, source, weight, mask, mode and enabled state of each.
- **Priority:** must

#### AC-UI-804.1 — Index order
- **Criterion:** For a binding with layers stored at indices 0, 1 and 2 in the order 2, 0, 1, the rows appear as index 0, 1, 2 with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.row_indices(ui.binding_rows([layer_at(2), layer_at(0), layer_at(1)])) == [0, 1, 2]).
evidence := concrete.
```

### REQ-UI-805 — One envelope per edit
- **Statement:** Each add, remove, reorder and field edit sends exactly one ANI layer command; a reorder at the end of the stack sends nothing.
- **Priority:** must

#### AC-UI-805.1 — Envelope counts
- **Criterion:** Ten field edits send ten `cmd:anim.layer_set` envelopes; Down on the last layer sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [binding_with_layers(), field_edit_count(10)].
do := [repeat(10, edit_field()), select_last_layer(), key("Down")].
expect := [layer_set_envelopes == 10, envelopes_on_down_on_last_layer == 0].
```

### TEST-UI-804 — Index order
- **Verifies:** AC-UI-804.1
- **Method:** unit

### TEST-UI-805 — Envelope counts
- **Verifies:** AC-UI-805.1
- **Method:** ui-interaction
