# Selection properties

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-395 to REQ-UI-399. The pixel selection is a
mask (`mask.*`, ASE, `editor/pixel-editor/selection/`); the object selection is `selection.*` (UI). This panel shows
both, and the saved mask slots.

## ui:panel.selection_properties — Selection properties

Two sections. **Pixel selection** shows the sprite's mask (ASE `RasterMask`): bounds, pixel count, and the
modify, invert, deselect, reselect and saved-slot actions. **Object selection** shows the count and kinds of
the items in `selection.items` (ARCH `SelectionTarget`), and the common properties of the selection go to the
properties inspector.

### Layout (px)

```
+-- Selection properties --------------------------------------------------------------+ 24
| v Pixel selection                                                                     | 20
|   Bounds     x 12  y 4   w 20  h 18          Pixels 214 of 1024                        | 24
|   Modify  [Expand 1 v] [Contract] [Border]   [Invert] [Deselect] [Reselect]            | 24
|   Saved   [ slot 1 v ] [Save] [Load] [Delete]                                          | 24
| v Object selection                                                                    | 20
|   3 items: 2 nodes, 1 scene object                                                    | 24
+--------------------------------------------------------------------------------------+
```

### Data source

- `qry:mask.get` for the current mask: bounds and pixel count. The pixel count is the number of set pixels,
  exact.
- `qry:app.status` and `selection.items` for the object section counts.
- Saved slots: the mask query list (`qry:mask.get` with the slot parameter).

### Controls

| Control | Command |
|---|---|
| Expand, Contract, Border | `cmd:mask.modify { kind, amount }` with `kind` one of `ModifyKind::Expand`, `Contract`, `Border`; the amount field takes the range of `amount` in `editor/pixel-editor/selection/modify-and-slots.md` §2.1 (it is not restated here). pixel editor has no Feather, so none is offered (`editor/pixel-editor/parity-gaps/paste-reference.md` §6) |
| Invert | `cmd:mask.invert` |
| Deselect | `cmd:mask.deselect` |
| Reselect | `cmd:mask.reselect` |
| Save | `cmd:mask.save` into the slot |
| Load | `cmd:mask.load` from the slot |
| Delete slot | `cmd:mask.delete_saved` |

Pixel-selection commands are undoable document edits (one history entry each). This applies to `cmd:mask.save` and
`cmd:mask.delete_saved` too: both are `mask.*` commands and each is one undoable history entry (ASE
`editor/pixel-editor/selection/commands.md`, undo of `mask.save` and `mask.delete_saved`; DEF-UI-R1-353). Object selection
changes are not undoable (session).

The footer "Pixels N of T" (DEF-UI-R1-353): N is the count of set pixels of the mask (`qry:mask.get`); T is the sprite's
canvas pixel count, `width × height` of the active sprite's size, so N ≤ T always. Both are integers.

### Selection

This panel has no selection of its own; it shows `selection.items` and the mask. An empty pixel selection
shows "No pixel selection" and disables the modify buttons.

### States

| State | Text |
|---|---|
| No pixel selection | "No pixel selection. Use a select tool or Select All." |
| No object selection | "Nothing selected." |
| Empty slot | "Slot N is empty." with Load disabled |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Expand; Contract; Border; Invert; Deselect; Reselect; Save to slot (submenu); Load from slot (submenu).

### Keyboard

Tab order of the buttons; Enter activates. The keyboard shortcuts for the mask operations are the keymap's
(ADR-0497), shown in tooltips, not handled here.

### Accessibility

Bounds and pixel count are read as "Pixel selection, bounds 12 by 4, width 20, height 18, 214 pixels".

### Native and browser

Identical.

### REQ-UI-395 — Mask summary
- **Statement:** The panel shows the mask's bounds and set-pixel count from `qry:mask.get`, and "No pixel selection" when no mask exists.
- **Priority:** must

#### AC-UI-395.1 — Exact count
- **Criterion:** For a mask of 214 set pixels in a 20 × 18 box, the panel shows "214" and "w 20 h 18", with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(pixel_count_text(mask_with(214, box(20, 18))) == "214" and size_text(mask_with(214, box(20, 18))) == "w 20 h 18").
evidence := concrete.
```

### REQ-UI-396 — Mask actions are commands
- **Statement:** Each mask action sends exactly one `cmd:mask.*` envelope of its named kind, and the amount is validated to the range of `cmd:mask.modify`.
- **Priority:** must

#### AC-UI-396.1 — Ranges
- **Criterion:** For each of `Expand`, `Contract` and `Border`, an amount of 0 and of 65 is rejected with zero envelopes sent, and 1 and 64 are accepted (the range of `ModifyKind`, `modify-and-slots.md` §2.1).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [mask_present()].
do := [enter_expand(0), enter_expand(65), enter_contract(0), enter_contract(65), enter_expand(1), enter_expand(64), enter_contract(1), enter_contract(64)].
expect := [envelopes_after_expand_0 == 0, envelopes_after_expand_65 == 0, envelopes_after_contract_0 == 0, envelopes_after_contract_65 == 0, accepted_expand_1 == true, accepted_expand_64 == true, accepted_contract_1 == true, accepted_contract_64 == true].
```

### REQ-UI-397 — Object section counts
- **Statement:** The object section shows the total count and the count per kind of `selection.items`.
- **Priority:** must

#### AC-UI-397.1 — Counts
- **Criterion:** For 2 nodes and 1 scene object the text reads "3 items: 2 nodes, 1 scene object", with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(object_section_text(selection_items(nodes(2), scene_objects(1))) == "3 items: 2 nodes, 1 scene object").
evidence := concrete.
```

### REQ-UI-398 — Empty slot cannot load
- **Statement:** Load is disabled for an empty slot, and sends nothing.
- **Priority:** must

#### AC-UI-398.1 — Disabled load
- **Criterion:** Load on an empty slot sends zero envelopes and the button is disabled.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [empty_slot()].
do := [click("Load")].
expect := [envelopes_sent == 0, load_button_disabled == true].
```

### REQ-UI-399 — Undo granularity
- **Statement:** Each pixel-selection command is one history entry, and object selection commands create none.
- **Priority:** must

#### AC-UI-399.1 — Entries
- **Criterion:** After 10 mask commands and 10 selection changes the undo count increases by exactly 10.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document(), undo_count_before()].
do := [apply_mask_commands(10), apply_selection_changes(10)].
expect := [undo_count_after == undo_count_before + 10].
```

### TEST-UI-395 — Mask summary
- **Verifies:** AC-UI-395.1
- **Method:** unit

### TEST-UI-396 — Mask ranges
- **Verifies:** AC-UI-396.1
- **Method:** ui-interaction

### TEST-UI-397 — Object counts
- **Verifies:** AC-UI-397.1
- **Method:** unit

### TEST-UI-398 — Empty slot
- **Verifies:** AC-UI-398.1
- **Method:** ui-interaction

### TEST-UI-399 — Undo granularity
- **Verifies:** AC-UI-399.1
- **Method:** integration
