# Parity gaps: layer mode and linked-cel indicators, and dragging the ends of a tag

Owner: ASE (area ASE, parity gap files). Identifiers: REQ-ASE-974 and REQ-ASE-975, TEST-ASE-974 and TEST-ASE-975. Decisions: ADR-1225.
The panel geometry is `frontend/panels/animation-timeline.md`; this file adds the rules that its section 8 (the indicators and the tag handles) cites. No new command is defined: both features send existing commands.

Sources, fetched 2026-12-12. The pixel editor Continuous Layers page (https://www.pixel-editor.org/docs/continuous-layers/) states that the timeline marks a layer with a continuous icon that says what kind of cels it prefers when they are copied: the
normal icon creates unlinked (copied) cels and the continuous icon creates linked cels; the Linked Cels page (https://www.pixel-editor.org/docs/linked-cels/) states that linked cels share their image and position and that an edit of one updates all
and shows them in the timeline with an illustration only. The pages describe neither icon in words. The Tags page (https://www.pixel-editor.org/docs/tags/) shows tags in the timeline without describing a resize; the release notes
(https://www.pixel-editor.org/release-notes/) state v1.3-beta1 "Added support to resize tags with drag & drop". All three are pixel editor features. The icons, the placement, the handle width and the clamping rules are Eidovra decisions (ADR-1225).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-974 | The layer mode indicator and the linked-cel mark of the timeline |
| Requirement | REQ-ASE-975 | Resizing a tag by dragging its ends in the tag band |

## 2. Layer mode indicator and linked-cel mark (REQ-ASE-974)

Eidovra stores two flags where pixel editor shows one icon: `prefer_linked_cels` (new cels are linked) and `continuous` (new cels copy the previous cel), `structure/cels.md` §4. The indicator shows the combined mode of an image layer:

| `prefer_linked_cels` | `continuous` | Mode | Meaning for a new frame |
|---|---|---|---|
| true | any | `Linked` | the new cel is linked to the nearest earlier cel (`cels.md` §4.1) |
| false | true | `Continuous` | the new cel is an independent copy of the nearest earlier cel (`cels.md` §4.2) |
| false | false | `Normal` | no cel is created |

```noema ui.layer_mode
def ui.layer_mode_code :: bool -> bool -> int.
ui.layer_mode_code(PreferLinked, Continuous) := ( PreferLinked -> 2 ; ( Continuous -> 1 ; 0 ) ).

def ui.layer_mode_next_code :: int -> int.
ui.layer_mode_next_code(Code) := ( Code == 0 -> 1 ; ( Code == 1 -> 2 ; 0 ) ).
```

The code `0` is `Normal`, `1` is `Continuous` and `2` is `Linked`.

**The indicator.** `ui:control.timeline.layer_mode` is a 20 by 20 px icon button at the right end of the name column of each image layer row (x from `NAME_COL_W - 20` to `NAME_COL_W`), drawn in the layer row of `ui:panel.timeline`. It is not drawn on group and tilemap layers
(they receive no cel from the rules above, `structure/layers.md` REQ-ASE-418). Its three icons are distinct shapes, so the mode is never shown by colour alone: `Normal` an empty ring, `Continuous` a ring with a right arrow, `Linked` two joined rings. Its tooltip names the mode ("Normal layer: new cels are not created", "Continuous layer: new cels copy the previous cel", "Linked layer: new cels link to the previous cel"). A click sends one
`cmd:layer.set_properties` that moves to the next mode (`Normal`, then `Continuous`, then `Linked`, then `Normal`) with a patch of exactly the two fields `prefer_linked_cels` and `continuous`: `Normal` is `(false, false)`, `Continuous` is `(false, true)`, `Linked` is `(true, false)`. The change is allowed on a locked layer
(`structure/layers.md` REQ-ASE-418). The layer name text of the row narrows by 20 px.

**The linked-cel mark.** A cel whose kind is `Linked` is drawn with a 2 px stripe in the token `accent` at the left edge of its cel cell (the "Linked cel mark" row of the Metrics table of `animation-timeline.md`); no other cel has the stripe. The mark is drawn in the body definition of the timeline and is part of the golden render. The cell's accessible name keeps "linked to frame N" (`animation-timeline.md` Accessibility).

### REQ-ASE-974 — Layer mode and linked-cel indicators

- **Statement:** Each image layer row shows the mode of its two flags by the rule of §2, a click moves to the next mode with one `cmd:layer.set_properties`, and every linked cel (and no other) carries the 2 px stripe.
- **Priority:** must

#### AC-ASE-974.1 — Mode and cycle

- **Criterion:** For each of the 4 flag combinations the mode code is 2 when `prefer_linked_cels` is set, else 1 when `continuous` is set, else 0; the next-mode function maps 0 to 1, 1 to 2 and 2 to 0; and three successive next-mode steps from any mode return to it.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, bool, all(C, bool,
        holds(ui.layer_mode_code(P, C) == ( P -> 2 ; ( C -> 1 ; 0 ) ))
        & holds(ui.layer_mode_next_code(ui.layer_mode_next_code(ui.layer_mode_next_code(ui.layer_mode_code(P, C)))) == ui.layer_mode_code(P, C)))).
evidence := exhaustive.
```

#### AC-ASE-974.2 — Click sends one patch

- **Criterion:** On an image layer in mode `Normal`, three clicks on `ui:control.timeline.layer_mode` send three `cmd:layer.set_properties`, each with the two fields of the next mode of §2 and no other field, leave the layer in `Normal` after the third, and the click also works on a locked layer; the indicator is absent on a group layer and on a tilemap layer.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), image_layer(mode(0)), locked_image_layer(mode(0)), group_layer(), tilemap_layer()].
do := [click("ui:control.timeline.layer_mode"), click("ui:control.timeline.layer_mode"), click("ui:control.timeline.layer_mode"), click_on_locked("ui:control.timeline.layer_mode")].
expect := [envelopes_sent == 4, patches_first_three == [patch(prefer_linked_cels(false), continuous(true)), patch(prefer_linked_cels(true), continuous(false)), patch(prefer_linked_cels(false), continuous(false))], mode_after_three == 0, locked_click_accepted == true, indicator_on_group == false, indicator_on_tilemap == false].
```

#### AC-ASE-974.3 — Linked-cel stripe

- **Criterion:** A golden render of a timeline with four layers whose cels include two linked cels draws a 2 px `accent` stripe at the left edge of exactly those two cel cells and of no other, zero pixel differences; the layer rows show the three distinct icons.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(4), frames(4), linked_cels(2), layer_modes([0, 1, 2, 0]))].
golden := stored_golden_image(criterion("AC-ASE-974.3")).
tolerance := exact.
expect := [stripe_cells == linked_cel_cells, stripe_width_px == 2, distinct_mode_icons == 3].
```

## 3. Dragging the ends of a tag (REQ-ASE-975)

The tag band of `ui:panel.timeline` draws each tag as a rectangle over its frame columns (`animation-timeline.md`, tag band 16 px). The two ends of the rectangle are handles, `ui:control.timeline.tag_handle`: the 4 px inside the left end and the 4 px inside the right end of the rectangle (for a one-column tag at the narrowest column width of 8 px the two zones meet in the middle, the left zone is the left 4 px). The pointer shows a horizontal resize cursor over a handle.

**The drag.** A press on a handle starts a drag on that tag and captures the pointer. While the pointer moves, the tag rectangle is previewed at the range of the rule below and no command is sent. A release sends exactly one `cmd:tag.set_properties` whose patch has only `frames` (`structure/tags.md`), with the previewed range; a release at the range the tag already had sends nothing (the no-op rule of `timeline/behaviour.md` §2); Escape cancels the drag and sends nothing. A press on the tag body is not a handle: the double-click that opens the tag properties dialog (`timeline/behaviour.md` §4.2) is unchanged.

**The rule (decision).** Let the tag cover frame indices `A` to `B` (inclusive, `A =< B`), the sprite have `N` frames and `P` be the frame column under the pointer, `P = (x - NAME_COL_W) / column_w` for `x >= NAME_COL_W` and `0` otherwise (`x` measured as in `animation-timeline.md` Metrics, so a pointer left of the grid is column 0; a pointer right of the last column is the last column through the clamp below). Dragging the left end gives the range `A' to B` with `A' = max(0, min(P, B))`; dragging the right end gives `A` to `B'` with `B' = max(A, min(P, N - 1))`. An end therefore never crosses the other end, so a tag keeps at least one frame, and never leaves the sprite. Other tags are not changed and may overlap (`structure/tags.md` §1); a tag's direction, repeat, colour and name are unchanged.

```noema ui.tag_drag
def ui.tag_drag_column :: int -> int -> int.
ui.tag_drag_column(ColumnW, X) := ( X >= 128 -> (X - 128) / ColumnW ; 0 ).

def ui.tag_left_end :: int -> int -> int.
ui.tag_left_end(P, B) := max(0, min(P, B)).

def ui.tag_right_end :: int -> int -> int -> int.
ui.tag_right_end(P, A, N) := max(A, min(P, N - 1)).
```

### REQ-ASE-975 — Resize a tag by dragging its ends

- **Statement:** Dragging the left or right end of a tag in the tag band changes only the end dragged, by the clamping rule of §3, and sends one `cmd:tag.set_properties` with only `frames` on release and nothing during the drag or on cancel.
- **Priority:** must

#### AC-ASE-975.1 — Clamping rule

- **Criterion:** For every tag range `A =< B` in a sprite of `N` frames (1 to 64) and every pointer column from 0 to 70, the left end drag gives `A' = max(0, min(P, B))` with `0 =< A' =< B`, and the right end drag gives `B' = max(A, min(P, N - 1))` with `A =< B' =< N - 1`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, int, all(A, int, all(B, int, all(P, int,
        holds(N >= 1 and N =< 64 and A >= 0 and A =< B and B < N and P >= 0 and P =< 70)
        => holds(ui.tag_left_end(P, B) >= 0 and ui.tag_left_end(P, B) =< B
                 and ui.tag_right_end(P, A, N) >= A and ui.tag_right_end(P, A, N) =< N - 1
                 and ui.tag_left_end(P, B) == ( P < B -> P ; B )
                 and ui.tag_right_end(P, A, N) == ( P > A -> ( P < N - 1 -> P ; N - 1 ) ; A )))))).
evidence := exhaustive.
```

#### AC-ASE-975.2 — Pointer to column

- **Criterion:** At column width 16, an x of 127 is column 0, 128 to 143 is column 0, 144 is column 1 and 208 is column 5.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.tag_drag_column(16, 127) == 0 and ui.tag_drag_column(16, 128) == 0 and ui.tag_drag_column(16, 143) == 0 and ui.tag_drag_column(16, 144) == 1 and ui.tag_drag_column(16, 208) == 5).
evidence := concrete.
```

#### AC-ASE-975.3 — One command on release

- **Criterion:** With a tag over frames 3 to 5 of a 10-frame sprite at column width 16, dragging its right handle to the pointer position of column 8 and releasing sends exactly one `cmd:tag.set_properties` whose patch is `frames` 3 to 8 only, and none during the drag; dragging its left handle to column 9 and releasing sends `frames` 5 to 5 (the left end stops at the right end); pressing Escape during a drag sends nothing and leaves the tag at 3 to 5; releasing at the original range sends nothing; one undo restores 3 to 5.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), sprite_frames(10), tag_range(3, 5), column_w(16)].
do := [drag(handle("right"), to_column(8)), release(), undo(), drag(handle("left"), to_column(9)), release(), undo(), drag(handle("right"), to_column(7)), key("Escape"), drag(handle("right"), to_column(5)), release()].
expect := [envelopes_during_drags == 0, first_release == cmd:tag.set_properties(frames(3, 8)), second_release == cmd:tag.set_properties(frames(5, 5)), envelopes_total == 2, tag_after_undo == range(3, 5), tag_after_escape == range(3, 5)].
```

## 4. Tests

### TEST-ASE-974 — Layer mode and linked-cel indicators
- **Verifies:** AC-ASE-974.1, AC-ASE-974.2, AC-ASE-974.3
- **Method:** exhaustive check of the four flag combinations, one ui-interaction run and one golden render.

### TEST-ASE-975 — Tag end drag
- **Verifies:** AC-ASE-975.1, AC-ASE-975.2, AC-ASE-975.3
- **Method:** exhaustive check of the clamping rule, fixed pointer columns and one ui-interaction run.
