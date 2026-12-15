# Frame and cel management

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-410 to REQ-UI-414. The frame and cel commands are PXL's
(`frame.*`, `cel.*`, ADR-0462 for duration, drag and lock rules). This panel is the table form of the same data,
for keyboard and screen-reader use and for exact numeric entry; the timeline is the spatial form.

## ui:panel.frames_cels — Frame and cel management

Two tables. **Frames**: index, duration in ms, tags containing the frame, user data text, and linked-cel count.
**Cels**: for the selected layer, one row per frame with the cel's position, opacity, z-index and link state.

### Layout (px)

```
+-- Frames: fox_sprite (8) ----------------------------+-- Cels: layer "Shading" ------------------+ 24
| #  dur ms  tags        user data                    | frame  x   y   opacity  z  link          | 20
| 1   100    walk        ...                          | 1      0   0   255      0   -           | 20
| 2   100    walk                                     | 2      0   0   255      0   1           | 20
| 3   120                                             | 3      –   –   –        –   none (empty)| 20
+-----------------------------------------------------+------------------------------------------+
| frames 8 · total 840 ms · cels 7 of 8                                                          | 20
+-------------------------------------------------------------------------------------------------+
```

- Columns: frames table 160 px wide per column group; row 20 px; numeric columns right-aligned.
- Cel rows with no cel show "–" and "none (empty)".

### Data source

- `qry:frame.list` (frames, durations, ids), `qry:tag.list` (tag membership), `qry:cel.list` for the selected layer,
  `qry:cel.get` for the link target name.

### Controls

| Control | Command |
|---|---|
| Duration cell (1 to 65 535 ms) | `cmd:frame.set_duration` (zero refused by ADR-0462: `err:panel.invalid_number` shown) |
| User data cell | `cmd:frame.set_user_data` |
| Cel x, y | `cmd:cel.set_properties` with position |
| Cel opacity | `cmd:cel.set_properties` with opacity |
| Cel z-index | `cmd:cel.set_properties` with z |
| Create cel (empty row) | `cmd:cel.create` with `Empty` at sprite size |
| Delete cel | `cmd:cel.delete` |
| Link to frame | `cmd:cel.link` with `CelLinkTarget` |
| Unlink | `cmd:cel.unlink` |
| `+ frame` | `cmd:frame.create` after the selected frame |
| Delete frame | `cmd:frame.delete` (locks do not protect frame deletion, ADR-0462; the dry run lists the cels it removes on locked layers) |
| Duplicate, Reverse | `cmd:frame.duplicate`, `cmd:frame.reverse` |

Opening and the timeline (DEF-UI-R5-661). This panel is the table form of the timeline (`animation-timeline.md`), for keyboard and screen-reader use and exact numeric entry. `preset(pixel_edit)` holds `ui:panel.timeline` and does not hold `ui:panel.frames_cels` (`application-shell/workspaces-presets.md` section 2.0c), so this panel is not open by default. Creating a cel does not need it: the menu row `ui:menu.cel.new_cel` sends `cmd:cel.create` for the layer and the frame selected in the timeline with no other panel open, and the row `Create cel` of this panel sends the same command for the row it is in. When the table form is wanted, the user opens the panel with `cmd:panel.open { panel: frames_cels }` (Window › Panels); the two forms then show the same selection.

Table cells commit by `common.md` §4.3. The frame table and the timeline selection are the same selection: a row
here selects frames for the timeline through `selection.items` (`SelectionTarget::Frame`).

### Selection

Row selection in the frames table is `SelectionTarget::Frame(Id<Frame>)` and row selection in the cels table is
`SelectionTarget::Cel { layer, frame }`; both use `selection.items` with the gestures of `common.md` §5 rule 2 (PXL
`behaviour.md` §1 defines the timeline gestures). Tag rows are `SelectionTarget::Tag(Id<Tag>)` items of `selection.items`, with the same gestures; the footer counts the
selected items of the kind the focus is in ("2 selected").

### States

| State | Text |
|---|---|
| No sprite | "No sprite is active." |
| No layer selected (cels table) | "Select a layer in the layer hierarchy to see its cels." |
| Layer is group | "Groups have no cels. Select an image layer." |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Frames: Insert, Duplicate, Delete, Reverse, Set duration (dialog). Cels: Create, Delete, Link, Unlink, Properties.

### Keyboard

Tab moves across cells in row order; Enter commits the draft; Up and Down move rows; Ctrl+Up and Ctrl+Down move the
selected frame within the frames table (`cmd:frame.move` by one place; refused when it would split a tag, PXL).

### Accessibility

Tables are `table` roles with column headers; the duration cell's name "Frame 3 duration, milliseconds, 120". The
empty cel row is announced "frame 3, no cel".

### Native and browser

Identical.

### REQ-UI-410 — Frame table content
- **Statement:** The frames table lists each frame in order with its index, duration, tag names and user data from `qry:frame.list` and `qry:tag.list`.
- **Priority:** must

#### AC-UI-410.1 — Content
- **Criterion:** For 8 frames with durations summing to 840 ms and tag "walk" on frames 1 and 2, the total reads "840 ms" and frames 1 and 2 show "walk", with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.total_text(ui.frames_table(8, 840, ui.walk_tags(1, 2))) == "840 ms" and ui.shows_tag(ui.frames_table(8, 840, ui.walk_tags(1, 2)), 1, "walk") and ui.shows_tag(ui.frames_table(8, 840, ui.walk_tags(1, 2)), 2, "walk")).
evidence := concrete.
```

### REQ-UI-411 — Duration range
- **Statement:** The duration cell accepts 1 to 65 535 ms; zero and larger values show `err:panel.invalid_number` and send nothing.
- **Priority:** must

#### AC-UI-411.1 — Boundaries
- **Criterion:** 0 and 65 536 send zero envelopes; 1 and 65 535 each send one `frame.set_duration`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.frames_cels"), duration_cell(frame(1))].
do := [enter_duration(0), enter_duration(65536), enter_duration(1), enter_duration(65535)].
expect := [envelopes_after(0) == 0, envelopes_after(65536) == 0, envelopes_after(1) == 1, envelopes_after(65535) == 1, last_envelope_name == "frame.set_duration"].
```

### REQ-UI-412 — Cel field commands
- **Statement:** Cel position, opacity and z edits send one `cmd:cel.set_properties` each, naming only the changed field.
- **Priority:** must

#### AC-UI-412.1 — Field-only payload
- **Criterion:** Changing opacity to 128 sends one envelope naming only opacity.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.frames_cels"), cel(layer("Shading"), frame(1))].
do := [set_opacity(128)].
expect := [envelopes_sent == 1, envelope_fields == ["opacity"], envelope_opacity == 128].
```

### REQ-UI-413 — Frame deletion over locked layers
- **Statement:** Frame delete removes cels on locked layers, and the dry run lists those cels before the real command.
- **Priority:** must

#### AC-UI-413.1 — Listed before removal
- **Criterion:** Deleting a frame with 2 cels on locked layers sends one dry run listing 2 cels, then one real delete, and zero real envelopes if cancelled.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("locked_layer_cels", 2), scenario("confirmed"), scenario("cancelled")].
do := [delete_frame(frame(1), confirmed), delete_frame(frame(1), cancelled)].
expect := [dry_run_sent == 1, dry_run_listed_cels == 2, real_delete_sent(confirmed) == 1, real_envelopes_sent(cancelled) == 0].
```

### REQ-UI-414 — Keyboard frame move
- **Statement:** Ctrl+Up and Ctrl+Down send one `cmd:frame.move` per press, or none if the move would split a tag.
- **Priority:** must

#### AC-UI-414.1 — Tag split refusal
- **Criterion:** A move that would split a tag sends zero envelopes and shows `err:frame.splits_tag`; a legal move sends one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenario("move_splits_tag"), scenario("legal_move")].
do := [key("Ctrl+Up", move_splits_tag), key("Ctrl+Up", legal_move)].
expect := [envelopes_sent(move_splits_tag) == 0, error_shown(move_splits_tag) == Err("frame.splits_tag"), envelopes_sent(legal_move) == 1].
```

### TEST-UI-410 — Frame content
- **Verifies:** AC-UI-410.1
- **Method:** unit

### TEST-UI-411 — Duration range
- **Verifies:** AC-UI-411.1
- **Method:** ui-interaction

### TEST-UI-412 — Cel fields
- **Verifies:** AC-UI-412.1
- **Method:** ui-interaction

### TEST-UI-413 — Locked-layer cels
- **Verifies:** AC-UI-413.1
- **Method:** ui-interaction

### TEST-UI-414 — Tag split
- **Verifies:** AC-UI-414.1
- **Method:** ui-interaction
