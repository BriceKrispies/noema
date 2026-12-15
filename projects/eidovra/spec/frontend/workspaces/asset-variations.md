# ui:ws.asset_variations — Asset variations workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-680..689. Mockup: [../mockups/asset-variations.svg](../mockups/asset-variations.svg).

## 1. Purpose

Define a family of related assets from one base generator instance (ADR-0256): set the count, seed policy and parameter spreads, inspect the members as a contact sheet, and materialize one member as an authored instance when the author wants to edit it. The workspace is the surface for `cmd:variation.*`; a variation set stores its definition only, and members are computed (ADR-0256).

## 2. Default panel arrangement

The default tree of this workspace is `preset(asset_variations)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock, one group (`ui:panel.asset_browser`, `ui:panel.document_hierarchy`), `H[a=260, b=*]`; the centre column `V[a=*, b=300]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.variations`; and the right dock `H[a=*, b=320]`, `V[a=520, b=*]`, holding the group `ui:panel.variation_set`, `ui:panel.generation_params` above the group `ui:panel.properties`, `ui:panel.log`.

Primary panel: `ui:panel.variations`. Diagnostics is `ui:panel.log`. The variation set column's Conflicts section (section 7.4) is a section of `ui:panel.variation_set`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(asset_variations)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Asset browser and document hierarchy | 48, 56, 260, 1000 | 48, 56, 260, 688 | 48, 56, 200, 560 |
| DOC group | 313, 56, 1282, 695 | 313, 56, 728, 383 | 253, 56, 542, 435 |
| Viewport | 313, 80, 1282, 671 | 313, 80, 728, 359 | 253, 80, 542, 411 |
| Variations contact sheet | 313, 756, 1282, 300 | 313, 444, 728, 300 | 253, 496, 542, 120 |
| Variation set and generation parameters | 1600, 56, 320, 520 | 1046, 56, 320, 520 | 800, 56, 200, 560 |
| Properties and diagnostics | 1600, 581, 320, 475 | 1046, 581, 320, 163 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 260 − 320 = 1282`; DOC height `995 − 300 = 695`; right groups 520 and `995 − 520 = 475`.
- 1366×768: no collapse step. Centre width `1308 − 580 = 728`; DOC height `683 − 300 = 383`; the right groups are 520 and `683 − 520 = 163`, which satisfies the 120-point minimum, so no clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The left dock has one group and no rail; the lower right group becomes the 24-point rail outside the 200-point right dock. Centre width `976 − 200 − 5 − 5 − 200 − 24 = 542`; DOC height `560 − 120 − 5 = 435`. Splitters: x 248 to 253, x 795 to 800, y 491 to 496. The viewport is 542 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Set name field, Member count (1 to 64, ADR-0256 limit), Seed policy (Fixed, Per member), Preview member selector (Base, 1 to N), Generate (`cmd:variation.generate`), Materialize selected (`cmd:variation.materialize`), Delete set (`cmd:variation.delete`).
- **Tool strip:** Select, Pan, Zoom (viewport tools).
- **Status bar:** member count, members computed, members materialized, job state.

## 4. Task-specific tools

- **Variation set editor** (`ui:panel.variation_set`): name, base instance (read-only reference), member count, seed policy, and a list of spread rows, one per parameter of the base instance. A spread row has a parameter, a minimum and a maximum within the parameter's declared bounds, and a distribution (uniform or stepped); `min > max` is refused in the field, not by command.
- **Variations contact sheet** (`ui:panel.variations`): a grid of member thumbnails, ordered by member index `k` (0-based, section 13 REQ-UI-686). Each cell shows the member index, its status (computed, materialized, overridden, not computed) and its parameter values on hover.
- **Member inspector** (`ui:panel.properties` with the selected member): the member's effective parameters and seed, read through `qry:variation.member`.

## 5. Components

```
AssetVariationsWorkspace
├─ ToolOptionsBar: SetName, MemberCount, SeedPolicy, PreviewSelect, Generate, Materialize, DeleteSet
├─ DockArea
│  ├─ AssetBrowser / DocumentHierarchy
│  ├─ Viewport (selected member preview)
│  ├─ VariationsSheet (grid of MemberCell, 64 maximum)
│  ├─ VariationSetEditor (SpreadRow × parameters, Conflicts section)
│  ├─ GenerationParameters (base instance, read-only here)
│  └─ Properties / Log
└─ StatusBar
```

## 6. Interaction state diagram (main task: define a set and materialize one member)

`NoSet` → (Create set) `Editing` → (spread or count committed) `Dirty` → (Generate) `Generating` (job) → `Ready` (sheet shows members) → (select member, press Materialize) `Materializing` → `Ready` with the member marked materialized. Cancel during `Generating` returns to `Dirty`. A failed generation returns to `Dirty` and shows the error on the set.

There is no automatic generation. A set becomes `Dirty` on any committed edit and stays `Dirty` until the user presses Generate. This is the only way a `Generating` job starts (decision in section 7.5).

## 7. Operations

### 7.1 Member count and spread edits

- Count: committed on Enter or blur; valid range 1 to 64 (ADR-0256). Out-of-range input is clamped in the field and the field shows the clamped value; no command is emitted for the rejected value.
- Spread: min and max committed on release or blur. Commit is refused in the field when `min > max` or a bound is outside the parameter's declared range; the row shows the error inline and no command is built.

### 7.2 Member selection and preview

Selecting a cell changes `SessionState` selection (the member index) through `cmd:selection.set` and asks the viewport for the member's render through `cmd:viewport.set_view` with the member's view. No document change.

### 7.3 Materialize

Materialize takes the selected member index `k` and runs `cmd:variation.materialize` as one transaction: it creates an authored `GeneratorInstance` with the member's parameters and seed, and records the member as materialized. The set is not changed for other members. The materialized instance diverges from the set (ADR-0256).

- A member that is **not computed** (the sheet has not yet generated it) cannot be materialized: the Materialize control is disabled for that cell, the cell shows "not computed", and no command is built. Only computed cells are materialized (section 9).
- A member that is **already materialized** is refused: the Materialize control is disabled for it, and a second press sends no command. The synthesis owner's already-materialized code is shown inline on the cell if the command is sent anyway (`_interfaces.md` §1).

### 7.4 Materialized marks under set changes

Materialized instances are authored data and are never removed by a change to the set. Each rule below is stated against ADR-0256, which makes members computed and materialized instances authored:

| Change | Materialized instances | Marks | Command and undo |
|---|---|---|---|
| Count lowered below a materialized index `k` | kept | kept; the cell for `k` is outside the count and is listed in the sheet's "outside count" row, still showing "materialized" | `cmd:variation.update`, one entry |
| Base instance changed (in its own workspace) | kept, diverged by ADR-0256 | kept | not a change of this set; no entry here |
| Spread or seed policy changed | kept | kept | `cmd:variation.update`, one entry |
| Set deleted | kept as ordinary authored instances | removed with the set definition | `cmd:variation.delete`, one entry; undo restores the definition and the marks |

### 7.5 Generation and auto-generate

There is no auto-generate. A committed edit makes the set `Dirty`; `cmd:variation.generate` runs only when the user presses Generate. A job starts only from Generate, and the job policy of index section 18 applies (one running generation per set; a pending input replaces a queued one, and a superseded running generation is cancelled with `cmd:job.cancel` when the pending input becomes due).

### 7.6 Member overrides and conflicts

A member cell shows "overridden" when the member has EDIT overrides that are attached to its structural keys. When a change to the set changes those keys, the overrides enter conflict and are listed in the Conflicts section of `ui:panel.variation_set`. The resolution commands are the `cmd:conflict.*` commands of `procedural-synthesis.md` section 7.1, one entry each.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Set created | `cmd:variation.create` | one entry |
| Count or spread committed | `cmd:variation.update` | one entry |
| Set deleted | `cmd:variation.delete` | one entry (restores definition and marks) |
| Generate | `cmd:variation.generate` (job) | none (derived) |
| Materialize selected | `cmd:variation.materialize` | one entry (one transaction) |
| Cell click | `cmd:selection.set` | none (session) |
| Preview selector | `cmd:viewport.set_view` | none (session) |
| Conflict resolution (section 7.6) | `cmd:conflict.keep`, `cmd:conflict.reanchor`, `cmd:conflict.discard`, `cmd:conflict.bake` | one entry each |
| Cancel job | `cmd:job.cancel` | none |

## 9. Focus and keyboard

- Arrow keys move the cell focus across the grid row by row; Home and End go to the first and last member; Enter selects.
- Space or M materializes the focused cell when it is computed and not yet materialized (single key; the grid is focused). On a cell that is not computed or is already materialized the key does nothing and builds no command.
- Escape in a spread row reverts the uncommitted value.
- Tab order: set name, count, seed policy, spread rows, grid, viewport, properties.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The properties and diagnostics group of the right dock becomes a 24-point rail at the window's right edge. The asset browser group stays in the left dock at full height.
- `H` minimal (640 to 719): step 3. The contact sheet (bottom dock) is 120 high; grid keyboard navigation still works, and the sheet opens as an overlay from its rail when the sheet is collapsed by the user.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical behaviour. Member generation runs as a job on the native pool or the browser worker pool (ADR-0908). Thumbnails are canonical renders (ADR-0004, ADR-0016), so the sheet shows the same pixels on both hosts.

## 12. End-to-end walkthrough

1. The user opens the workspace and selects a creature instance in the asset browser: `cmd:selection.set`.
2. The user presses Create set: `cmd:variation.create` with count 8 and seed policy Per member.
3. The user sets a spread for `leg.length` between 0.8 and 1.2 (committed on release): `cmd:variation.update`.
4. The user presses Generate: `cmd:variation.generate` starts; the sheet fills with 8 computed members as the job completes.
5. The user selects member 3 and presses Materialize: `cmd:variation.materialize` creates an authored instance; the member cell shows "materialized".
6. Ctrl+Z reverts the materialize in one step (one transaction).

## 13. Requirements and acceptance criteria

### REQ-UI-680 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-680.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)]), fixture("asset variations workspace default arrangement")].
do := [open_workspace("asset_variations")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => region_rects(S) == section_2_rects("asset_variations", S))].
```

#### AC-UI-680.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/asset-variations.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("asset_variations", Size)].
golden := stored_golden_image(workspace("asset_variations"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_region_rects("asset_variations", S) == section_2_rects("asset_variations", S))].
```

### REQ-UI-681 — Member count range

- **Statement:** The member count is an integer from 1 to 64 inclusive.
- **Priority:** must

#### AC-UI-681.1 — Clamp

- **Criterion:** Entering 0 shows 1, entering 65 shows 64, and no command is emitted for a rejected value; entering 64 emits one `cmd:variation.update` with count 64.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.field_shown("member_count", "0") == "1" and array.len(ui.field_command_ids("member_count", "0")) == 0
              and ui.field_shown("member_count", "65") == "64" and array.len(ui.field_command_ids("member_count", "65")) == 0
              and ui.field_command_ids("member_count", "64") == ["cmd:variation.update"]
              and ui.field_command_arg("member_count", "64", "count") == 64).
evidence := concrete.
```

### REQ-UI-682 — Spread validation before commit

- **Statement:** A spread with minimum greater than maximum, or a bound outside the parameter's declared range, is not committed.
- **Priority:** must

#### AC-UI-682.1 — Refused spread

- **Criterion:** `min = 1.2, max = 0.8` emits zero commands and marks the row with an error; `max = 3.0` for a parameter declared to 2.0 emits zero commands.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.spread_command_ids(1.2, 0.8)) == 0 and ui.spread_row_marked_error(1.2, 0.8)
              and array.len(ui.spread_bound_command_ids(3.0, 2.0)) == 0).
evidence := concrete.
```

### REQ-UI-683 — Members are never stored by the workspace

- **Statement:** Generate and member selection store no member in the project; only Materialize creates an authored instance.
- **Priority:** must

#### AC-UI-683.1 — No stored members

- **Criterion:** After Generate and selecting all 64 members, the document canonical encoding is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("variation set with count 64")].
do := [cmd:variation.generate(), select_all_members(64)].
expect := [document_canonical_encoding_after == document_canonical_encoding_before].
```

### REQ-UI-684 — Materialize is one undoable transaction

- **Statement:** Materialize is one history entry and undo removes the materialized instance and its mark together.
- **Priority:** must

#### AC-UI-684.1 — Undo

- **Criterion:** After Materialize and one undo, the instance count and the document canonical encoding equal the values before Materialize.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("variation set with generated members")].
do := [select_member(3), cmd:variation.materialize(3), undo()].
expect := [instance_count_after_undo == instance_count_before, document_canonical_encoding_after_undo == document_canonical_encoding_before].
```

### REQ-UI-685 — Materialized members are marked and refused twice

- **Statement:** A second Materialize of the same member sends no command, and the Materialize control of a computed member is enabled only while that member is not materialized.
- **Priority:** must

#### AC-UI-685.1 — Refusal

- **Criterion:** Materialize pressed twice on member 3 applies one transaction; the second press sends no command and the history head does not move. Materialize on a cell showing "not computed" sends no command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("variation set with generated members"), fixture("member showing not computed")].
do := [select_member(3), press("Materialize"), press("Materialize"), select_not_computed_member(), press("Materialize")].
expect := [materialize_transactions_applied == 1, commands_on_second_press == 0, history_head_after_second_press == history_head_after_first_press, commands_on_not_computed_cell == 0].
```

#### AC-UI-685.2 — Marks survive a count change

- **Criterion:** Materialize member 6 of 8, then set the count to 4: the instance count is unchanged, cell 6 is outside the count and shows "materialized", and undo of the count change restores it inside the count.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("variation set of 8 members")].
do := [cmd:variation.materialize(6), cmd:variation.update(definition(count(4))), undo()].
expect := [instance_count_after_count_change == instance_count_before, cell_6_outside_count_after_count_change == true, cell_6_shows_materialized_after_count_change == true, cell_6_inside_count_after_undo == true].
```

### REQ-UI-686 — Contact sheet order

- **Statement:** Sheet cells are ordered by member index from 0 to count − 1, row-major, with the number of columns chosen as the smallest integer `c` such that `c × c ≥ count`, capped at 8.
- **Priority:** must

#### AC-UI-686.1 — Order

- **Criterion:** For count 8 the sheet has 3 columns, cell 0 is top-left, cell 7 is row 2, column 1; for count 64 the sheet has 8 columns.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.sheet_columns(8) == 3 and ui.sheet_row(0, 8) == 0 and ui.sheet_column(0, 8) == 0
              and ui.sheet_row(7, 8) == 2 and ui.sheet_column(7, 8) == 1 and ui.sheet_columns(64) == 8).
evidence := concrete.
```

### REQ-UI-687 — Keyboard reach of the sheet

- **Statement:** The grid is fully navigable and materializable from the keyboard.
- **Priority:** must

#### AC-UI-687.1 — Keyboard

- **Criterion:** A keyboard-only script selects member 5 and materializes it with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("asset variations sheet with generated members")].
do := [select_member_by_keyboard(5), materialize_by_keyboard()].
expect := [pointer_events == 0, commands_issued == ["cmd:variation.materialize"], materialized_members == [5]].
```

### REQ-UI-688 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-688.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [open_workspace("asset_variations")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

### REQ-UI-689 — Set changes keep materialized instances

- **Statement:** No change to a variation set removes or alters a materialized instance, and deleting the set is one undoable entry.
- **Priority:** must

#### AC-UI-689.1 — Delete keeps instances

- **Criterion:** With two members materialized, deleting the set leaves both instances in the document with equal canonical encoding, and one undo restores the definition and both marks.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("variation set with two members materialized")].
do := [cmd:variation.delete(), undo()].
expect := [instances_after_delete == instances_before_delete, definition_after_undo == definition_before_delete, materialized_marks_after_undo == materialized_marks_before_delete].
```

## 14. Errors

The synthesis owner's already-materialized code and the variation payload errors of `cmd:variation.*` are shown inline on the cell or the set row (`_interfaces.md` §1). Workspace errors: see [errors.md](errors.md).

## 15. Accessibility

- Each grid cell announces its index, status and parameter values; the cell's status is text, not colour alone.
- Keyboard-only use is complete (REQ-UI-687).
- Reduced motion removes the thumbnail fade on generation; cells update in place.

## 16. Test identifiers

### TEST-UI-680 — Layout, keyboard reach and floors

- **Verifies:** AC-UI-680.1, AC-UI-687.1, AC-UI-688.1
- **Method:** ui-interaction

### TEST-UI-681 — Count, spread and sheet order

- **Verifies:** AC-UI-681.1, AC-UI-682.1, AC-UI-686.1
- **Method:** unit

### TEST-UI-682 — Members, materialize, marks and undo

- **Verifies:** AC-UI-683.1, AC-UI-684.1, AC-UI-685.1, AC-UI-685.2, AC-UI-689.1
- **Method:** integration

### TEST-UI-683 — Golden screenshots at three sizes

- **Verifies:** AC-UI-680.2
- **Method:** golden-image
