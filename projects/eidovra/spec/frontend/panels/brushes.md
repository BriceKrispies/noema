# Brushes

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-390 to REQ-UI-394. Brush data and rules are
PXL's (`brush.*`, `PXL Brush`, ADR-0452: a library brush's body is copied into the stroke payload).

## ui:panel.brushes — Brushes

Lists the brushes of the active sprite (built-in and custom), shows the active brush's shape, size, angle and
ink, and edits custom brushes. The active brush is session state (`brush.set_active`).

### Layout (px)

```
+-- Brushes ----------------------------------------------- [+ custom] [dup] [del] --+ 24
| Built-in                              | Active: Round 3 px                              |
|  o Round 1      o Square 1           | Shape  [ Round v ]  Size [ 3 ] px              | 24
|  o Round 3  *   o Line 1             | Angle  [ 0 ] °      Ink  [ Simple v ]          | 24
| Custom                                | Pixel-perfect applies only to 1 px Round/Square| 20
|  o bark_stamp                        | Preview 64 × 64 (stroke sample, canonical)      | 96
+--------------------------------------+------------------------------------------------+
```

- Left list 180 px; right column flexible. Preview 64 × 64 px rendered with the canonical renderer.

### Data source

- `qry:brush.list` (built-in and custom), `qry:brush.get` for the active brush's record.
- The active brush id is session state read through `qry:app.status`.

### Controls

| Control | Command |
|---|---|
| Brush row click | `cmd:brush.set_active` |
| `+ custom` | `cmd:brush.create_custom` (from the current body or a selected image region) |
| `dup` | `cmd:brush.create_custom` with the copy of the body |
| `del` | `cmd:brush.delete` (built-in brushes are not deletable; the entry is disabled with the reason) |
| Shape, size, angle, ink fields | `cmd:tool.set_settings` (the tool's brush settings are session state, ADR-0452 for the stroke copy) |
| Recolour | `cmd:brush.recolour` |

Size is in px, range 1 to 64 (the owner's limit); angle in degrees, 0 to 359.

### Selection

- One brush row is clicked to make it the active brush (`cmd:brush.set_active`). The active brush is session tool state, not
  a selection: it is not in `selection.items` (`SelectionTarget` has no brush variant, `common.md` §5 rule 4).

### States

| State | Text |
|---|---|
| No custom brushes | Custom group shows "No custom brushes. Use + custom." |
| Brush missing | "The active brush no longer exists. Round 1 is active." (the owner's fallback is shown; no error) |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Set active; Duplicate; Delete (custom only); Recolour; Show in tool options (local action `OpenPanel(ToolOptions)`).

### Keyboard

Listbox model; Enter sets active; the fields follow the Tab order of the table.

### Accessibility

Each brush row's name includes its shape and size ("Round, 3 pixels, active").

### Native and browser

Identical.

### REQ-UI-390 — Brush list sources
- **Statement:** The list shows the built-in group first, then custom brushes in name order, from `qry:brush.list`.
- **Priority:** must

#### AC-UI-390.1 — Order
- **Criterion:** With 3 built-in and 2 custom brushes, the rows are the 3 built-in in query order followed by the 2 custom sorted by name, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, ui.brush_query_result, holds(ui.builtin_count(L) == 3 and ui.custom_count(L) == 2) => holds(ui.brush_rows(L) == array.concat(ui.builtins_in_query_order(L), array.sort(ui.customs(L), ui.before_name)))).
evidence := universal.
```

### REQ-UI-391 — Active brush is session state
- **Statement:** Choosing a brush sends `cmd:brush.set_active` and creates no history entry.
- **Priority:** must

#### AC-UI-391.1 — No history entry
- **Criterion:** Choosing 20 brushes in turn leaves the undo count unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [brushes_available(), undo_count_recorded()].
do := [repeat(20, choose_brush())].
expect := [undo_count_after == undo_count_before].
```

### REQ-UI-392 — Built-in brushes are not deletable
- **Statement:** The delete action is disabled for every built-in brush with the stated reason and sends nothing.
- **Priority:** must

#### AC-UI-392.1 — Disabled delete
- **Criterion:** Delete on a built-in brush sends zero envelopes and shows "Built-in brushes cannot be deleted".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [builtin_brush_selected()].
do := [activate(delete())].
expect := [envelopes_sent == 0, notice_text == "Built-in brushes cannot be deleted"].
```

### REQ-UI-393 — Size and angle ranges
- **Statement:** Size accepts 1 to 64 px and angle accepts 0 to 359 degrees; other values show `err:panel.invalid_number` without an envelope.
- **Priority:** must

#### AC-UI-393.1 — Boundaries
- **Criterion:** Sizes 0 and 65 and angles −1 and 360 are rejected with zero envelopes; 1, 64, 0 and 359 are accepted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [brush_size_field(), brush_angle_field()].
do := [type_size("0"), commit(), type_size("65"), commit(), type_size("1"), commit(), type_size("64"), commit(), type_angle("-1"), commit(), type_angle("360"), commit(), type_angle("0"), commit(), type_angle("359"), commit()].
expect := [rejected_values_envelopes == 0, accepted_values_envelopes == 4, rejected_error == Err("panel.invalid_number")].
```

### REQ-UI-394 — Pixel-perfect note
- **Statement:** The note "Pixel-perfect applies only to 1 px Round or Square" is shown whenever the active brush is not 1 px Round or Square.
- **Priority:** must

#### AC-UI-394.1 — Note visibility
- **Criterion:** The note is visible for a 3 px Round brush and hidden for a 1 px Square brush, with zero mismatches over the 4 shapes × 2 sizes matrix.
- **Verification:** ui-interaction
- **Class:** exact
- **Test:** ? The criterion is 'zero mismatches over the 4 shapes x 2 sizes matrix', but the text names neither the four shapes nor the two sizes of the matrix. It names only 'a 3 px Round brush' (visible) and 'a 1 px Square brush' (hidden) and the shapes Round and Square. Readings: (a) the owner names the four shapes and the two sizes; (b) the matrix is the four shapes and two sizes of the brush panel's own list, which is not written in this file.

### TEST-UI-390 — Brush list order
- **Verifies:** AC-UI-390.1
- **Method:** unit

### TEST-UI-391 — Session active brush
- **Verifies:** AC-UI-391.1
- **Method:** integration

### TEST-UI-392 — Built-in delete
- **Verifies:** AC-UI-392.1
- **Method:** ui-interaction

### TEST-UI-393 — Ranges
- **Verifies:** AC-UI-393.1
- **Method:** ui-interaction

### TEST-UI-394 — Pixel-perfect note
- **Verifies:** AC-UI-394.1
- **Method:** ui-interaction
