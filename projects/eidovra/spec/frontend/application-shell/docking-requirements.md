# Docking requirements

Owner: UI. Requirements `REQ-UI-030` to `REQ-UI-039` for the operations and rules of [docking.md](docking.md). Each criterion names the section
of docking.md it checks. Tests that verify these criteria are listed in [testing.md](testing.md) §3.

## 16. Requirements

Section numbers match docking.md.

### REQ-UI-030 — The dock tree is the only layout representation and keeps its invariants

- **Statement:** Every layout operation of §4 returns a `DockTree` that satisfies INV-UI-001, INV-UI-002, INV-UI-006, INV-UI-007 and INV-UI-008, or returns an error and leaves the input unchanged.
- **Priority:** must

#### AC-UI-030.1 — Invariants hold over random operation sequences

- **Criterion:** For 10 000 seeded sequences of 1 to 64 operations drawn from dock_move, resize_split, select_tab, set_collapsed, open_panel and close_panel over trees of up to 12 panels, every intermediate tree satisfies INV-UI-001 to INV-UI-008 exactly, and every failed operation leaves the tree equal to its input.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, dock.operation_run, holds(array.all(dock.intermediate_trees(Q), T => array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008"], N => ui.invariant_holds(T, N))) and array.all(dock.steps(Q), X => (\+ dock.step_failed(X)) or dock.tree_after(X) == dock.tree_before(X)))).
evidence := sampled(gen.DockOperationRun, 10000).
```

### REQ-UI-031 — Drag-to-dock targets are a pure function of pointer position and layout

- **Statement:** The drop target for a pointer position is computed by §8.4 from the allocated rectangles only, and the drag preview is the result of applying the drop operation to the current tree.
- **Priority:** must

#### AC-UI-031.1 — Drop target table

- **Criterion:** For the fixed layouts and pointer positions of TEST-UI-031's table, §8.4 returns the listed target in every row, with 0 mismatches over 2 000 generated positions per layout.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The criterion refers to "TEST-UI-031's table" (testing.md section 3, "Drop-target table") and "2 000 generated positions per layout". The table is the set of fixed layouts and rows; the generated positions per layout are not given a generator, and the layouts of the table are not named in the criterion. The statement needs the table's rows as data, and the generator for the positions. Please name the generator or the rule that generates the 2 000 positions.

#### AC-UI-031.2 — Preview equals committed result

- **Criterion:** For every gesture in the replay corpus, the rectangles drawn in the preview equal the rectangles of the tree after the committed operation, in integer points, for every row.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [replay_corpus(gestures)].
expect := [preview_rectangles == committed_tree_rectangles, mismatched_rows == 0, rectangle_unit == integer_points].
```

### REQ-UI-032 — Split ratios, minimum sizes and resizing

- **Statement:** A split's children share its extent exactly, neither child is smaller than its minimum when the extent allows it, and a splitter gesture commits one `Permille` size (docking.md §1). A `FirstFixed` or `SecondFixed` child keeps its fixed points on every resize; a `SecondFit` child takes its panel's preferred extent, at most half of the split (ADR-1648).
- **Priority:** must

#### AC-UI-032.1 — Allocation sums, minima and minimum-extent clamp

- **Criterion:** For every split of the allocation corpus and every extent `L` from 0 to 4096 points, with `avail = max(0, L - SPLITTER_W)`:
  `first + second + SPLITTER_W` equals `L` when `L >= SPLITTER_W` (below it `avail` is 0 and both extents are 0); when `avail >= m1 + m2`, `first >= m1` and `second >= m2`; when `avail < m1 + m2`, `first == min(m1, avail)`
  and `second == avail - first`. The corpus includes the boundary extents `L = 0`, `L = SPLITTER_W`, `L = m1 + m2 + SPLITTER_W - 1` and `L = m1 + m2 + SPLITTER_W`.
  0 violations.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, dock.allocation_case, holds(0 =< extent(C) and extent(C) =< 4096) => ((holds(extent(C) >= shell.splitter_w) => holds(dock.first_fixed(extent(C), requested(C), min1(C), min2(C)) + (dock.avail(extent(C)) - dock.first_fixed(extent(C), requested(C), min1(C), min2(C))) + shell.splitter_w == extent(C))) & (holds(dock.avail(extent(C)) >= min1(C) + min2(C)) => holds(dock.first_fixed(extent(C), requested(C), min1(C), min2(C)) >= min1(C) and dock.avail(extent(C)) - dock.first_fixed(extent(C), requested(C), min1(C), min2(C)) >= min2(C))) & (holds(dock.avail(extent(C)) < min1(C) + min2(C)) => holds(dock.first_fixed(extent(C), requested(C), min1(C), min2(C)) == min(min1(C), dock.avail(extent(C))) and dock.avail(extent(C)) - dock.first_fixed(extent(C), requested(C), min1(C), min2(C)) == dock.avail(extent(C)) - min(min1(C), dock.avail(extent(C))))))).
evidence := exhaustive.
```

#### AC-UI-032.3 — Splitter hit zone

- **Criterion:** For every splitter of the corpus, a pointer at `x` starts a splitter gesture exactly when `gap_start - 0.5 <= x < gap_end + 0.5`
  (total width `ShellMetrics::splitter_hit` = 8 points, centred on the `SPLITTER_W` gap), for every integer `x` in the 12 points around the gap, with 0 mismatches.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The hit zone is stated twice: as the interval gap_start - 0.5 <= x < gap_end + 0.5, which covers SPLITTER_W + 1 integers if gap_end is the end of the gap and gap_start its start, and as "total width ShellMetrics::splitter_hit = 8 points, centred on the SPLITTER_W gap". Those agree only for one value of SPLITTER_W (7 points for the gap with the interval as written), or if gap_end is exclusive. Also "the 12 points around the gap" has no defined extent. Which is the exact zone, and what are gap_start, gap_end and the 12-point neighbourhood?

#### AC-UI-032.4 — One clamp for every splitter

- **Criterion:** For every extent `L` from 0 to 4096 and 200 requested first-child extents, the clamp of §5.2a gives `first == clamp(p, m1, avail - m2)` when `avail >= m1 + m2` and `first == min(m1, avail)` otherwise, for the dock-tree inputs (`m1`, `m2` from `min_extent`, `sep` 5) and for the panel-body inputs (`m1 = m2 = 96`, `sep` 0); a dock-tree splitter in a side dock stops at 200 points and one in a panel body stops at 96 points, with 0 mismatches.
- **Verification:** exhaustive
- **Class:** exact
- **Formal:** ? The verification is exhaustive, so the 200 requested first-child extents must be a fixed finite set. The criterion does not say which 200 values (a range, a listed set, or a generated sample). Which set of 200 requested extents is meant, and is the dock-tree case with m1 and m2 from min_extent the only one of the two input sets that needs the side-dock stop at 200 points?

#### AC-UI-032.2 — One commit per splitter gesture

- **Criterion:** A replayed splitter drag of 300 pointer samples issues exactly one `cmd:workspace.resize_split` when the value changed and none when it did not, with the value equal to the last sample's clamped `Permille` value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [splitter_drag(samples(300))].
do := [replay_drag(300)].
expect := [resize_split_commands == (value_changed == true -> 1 ; 0), issued_value == last_sample_clamped_permille].
```

### REQ-UI-033 — Tab groups

- **Statement:** A tab group selects, reorders, overflows and closes tabs as §6 states, with keyboard equivalents for every pointer action.
- **Priority:** must

#### AC-UI-033.1 — Overflow lists every tab

- **Criterion:** With 32 tabs in one group at a 240-point strip, the overflow list contains all 32 entries in tree order, and activating entry k makes tab k active, for every k.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tab_group(tabs(32)), strip_width(240)].
do := [activate_overflow_entry(0), activate_overflow_entry(1), activate_overflow_entry(2), activate_overflow_entry(3), activate_overflow_entry(4), activate_overflow_entry(5), activate_overflow_entry(6), activate_overflow_entry(7), activate_overflow_entry(8), activate_overflow_entry(9), activate_overflow_entry(10), activate_overflow_entry(11), activate_overflow_entry(12), activate_overflow_entry(13), activate_overflow_entry(14), activate_overflow_entry(15), activate_overflow_entry(16), activate_overflow_entry(17), activate_overflow_entry(18), activate_overflow_entry(19), activate_overflow_entry(20), activate_overflow_entry(21), activate_overflow_entry(22), activate_overflow_entry(23), activate_overflow_entry(24), activate_overflow_entry(25), activate_overflow_entry(26), activate_overflow_entry(27), activate_overflow_entry(28), activate_overflow_entry(29), activate_overflow_entry(30), activate_overflow_entry(31)].
expect := [overflow_entry_count == 32, overflow_in_tree_order == true, activation_makes_tab_active == true].
```

#### AC-UI-033.2 — Keyboard tab navigation

- **Criterion:** With a focused group of 5 tabs and each starting active index 0 to 4, ArrowRight, ArrowLeft, Home and End each move only the roving focus (`UiTransient.tab_focus`: from the last tab ArrowRight stays on the last, from the first tab ArrowLeft stays on the first, Home goes to index 0, End to index 4) and leave `TabGroup::active` unchanged with 0 commands issued; Enter or Space then issues exactly one `cmd:workspace.select_tab` for the focused index and sets `active` to it; `Ctrl+Tab` and `Ctrl+Shift+Tab` each issue one `cmd:workspace.select_tab` with the next and previous index, wrapping, with 0 differences over the 20 combinations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tab_group(tabs(5)), active_index_in([0, 1, 2, 3, 4]), tab_focus_start(active)].
do := [key("ArrowRight"), key("ArrowLeft"), key("Home"), key("End"), key("Enter"), key("Space"), key("Ctrl+Tab"), key("Ctrl+Shift+Tab")].
expect := [tab_focus_after_ArrowRight == min(active + 1, 4), tab_focus_after_ArrowLeft == max(active - 1, 0), tab_focus_after_Home == 0, tab_focus_after_End == 4, active_unchanged_by_arrows == true, arrow_commands_issued == 0, enter_or_space_select_tab_commands == 1, active_after_enter_or_space == focused_index, ctrl_tab_select_tab_commands == 1, ctrl_tab_index == (active + 1) rem 5, ctrl_shift_tab_select_tab_commands == 1, ctrl_shift_tab_index == (active + 4) rem 5, differences == 0].
```

### REQ-UI-034 — Floating panels stay inside the workspace

- **Statement:** A floating window's rectangle always satisfies the validity rule of §7.1 after each move, resize, open or drop.
- **Priority:** must

#### AC-UI-034.1 — Clamp is total and idempotent

- **Criterion:** For 100 000 random rectangles, including negative and non-finite-free extremes within ±100 000 points, `clamp_rect` returns a rectangle that satisfies §7.1, and `clamp_rect(clamp_rect(r)) == clamp_rect(r)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, rect, holds(dock.valid_floating_rect(dock.clamp_rect(R)) and dock.clamp_rect(dock.clamp_rect(R)) == dock.clamp_rect(R))).
evidence := sampled(gen.FloatRect(100000), 100000).
```

#### AC-UI-034.2 — Z order

- **Criterion:** After activating any floating window of a set of 16, that window is last in `floating` and every other window keeps its relative order, for every choice.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, floating_index, holds(dock.floating_after_activate(floating_set(16), K) == array.concat(dock.without_at(floating_set(16), K), [dock.at(floating_set(16), K)]))).
evidence := exhaustive.
```

### REQ-UI-035 — Collapse keeps the expanded size

- **Statement:** A collapsed group occupies the strip size of §5.1 and expanding it restores the split's previous size.
- **Priority:** should

#### AC-UI-035.1 — Strip size

- **Criterion:** A collapsed group in a vertical parent has extent 24 points and in a horizontal parent 40 points, for every parent extent that the allocation of §5.2 can produce.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, extent, holds(dock.allocation_produces(E)) => holds(dock.collapsed_strip_extent(Vertical(), E) == 24 and dock.collapsed_strip_extent(Horizontal(), E) == 40)).
evidence := universal.
```

#### AC-UI-035.2 — Expansion restores size

- **Criterion:** Collapsing then expanding a group leaves its split's `size` equal to the value before collapsing, for 1000 random trees.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, dock_tree, all(G, node_id, holds(dock.is_tab_group(T, G)) => holds(dock.split_size(dock.expand(dock.collapse(T, G), G), G) == dock.split_size(T, G)))).
evidence := sampled(gen.DockTree, 1000).
```

#### AC-UI-035.3 — Rail overlay

- **Criterion:** For each of 100 generated layouts that have at least one rail (docking.md §5.5 and §10b): `cmd:ui.rail_overlay_set { group: Some(g) }` sets `rail_overlay` to `g` with `return_focus` equal to the previous focus and focus to `RailOverlay(g)`; a second command with `None` (the second click on the same rail), or one Escape, sets `rail_overlay` to `None` and focus to `return_focus`; setting another rail replaces the overlay; after a `dock_move`, `group_move`, `panel.close` or workspace activation `rail_overlay` is `None`; and a layout in which `g` is no longer a rail shows no overlay, with 0 violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layouts(generated(100), at_least_one_rail)].
do := [rail_overlay_set(Some(g)), rail_overlay_set(None()), escape(), rail_overlay_set(other_rail), dock_move(), group_move(), panel_close(), workspace_activation(), layout_where_g_is_not_rail()].
expect := [rail_overlay_after_set == g, return_focus == previous_focus, focus == RailOverlay(g), rail_overlay_after_second_click == None(), focus_after_second_click == return_focus, rail_overlay_after_escape == None(), focus_after_escape == return_focus, other_rail_replaces_overlay == true, rail_overlay_after_dock_move == None(), rail_overlay_after_group_move == None(), rail_overlay_after_panel_close == None(), rail_overlay_after_workspace_activation == None(), overlay_shown_for_non_rail == false, violations == 0].
```

### REQ-UI-036 — Closing and restoring panels

- **Statement:** Closing a panel remembers its path, and opening it with `Restore` returns it to the same place when that place still exists.
- **Priority:** must

#### AC-UI-036.1 — Restore to the recorded place or its nearest surviving ancestor

- **Criterion:** For 1000 random trees and one closed panel each, with no other operation between close and `open_panel(Restore)`: when the group at the recorded
  `ClosedSlot::path` still exists, the panel is a tab of that group; otherwise the panel is inserted by the rule of §4.6 step 2 at the nearest surviving ancestor
  (an `Edge` drop of the nearest group under the split that stopped the walk). The recorded `path` is the path after the close, so the test computes the expected
  group from the tree produced by the close. 0 exceptions. Tree equality with the pre-close tree is not required, because a close may promote a sibling and
  the split that held the panel is not restored.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, closed_panel_case, holds(( dock.recorded_group_exists(C) -> dock.is_tab_of(dock.panel_of(C), dock.recorded_group(C), dock.restored_tree(C)) ; dock.restored_at_nearest_ancestor(C, dock.restored_tree(C)) ))).
evidence := sampled(gen.ClosedPanelCase, 1000).
```

#### AC-UI-036.2 — Closed-slot memory is bounded

- **Criterion:** After closing 100 different panels, `closed` holds exactly 64 entries, and they are the 64 most recent closures.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(dock.closed_after_closures(closure_sequence(100))) == 64 and dock.closed_after_closures(closure_sequence(100)) == dock.last_n(dock.closures(closure_sequence(100)), 64)).
evidence := concrete.
```

### REQ-UI-037 — Focus follows activation and survives closing

- **Statement:** Focus is set by press, tab selection, opening and window activation, and when the focused panel closes it moves as §9.1 states.
- **Priority:** must

#### AC-UI-037.1 — Focus after close

- **Criterion:** For every position of the focused panel in a 3-tab group next to a split, closing it focuses the group's active tab; for a group with one tab, the nearest group in tree order; and for the last panel of the workspace, `FocusRegion::Workspace`. 0 exceptions over all positions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, three_tab_focus_close_case, holds(dock.focus_after_close(P) == dock.active_tab(dock.group_after_close(P)))) & all(P, one_tab_focus_close_case, holds(dock.focus_after_close(P) == dock.nearest_group_in_tree_order(P))) & all(P, last_panel_focus_close_case, holds(dock.focus_after_close(P) == Workspace())).
evidence := [exhaustive, exhaustive, exhaustive].
```

### REQ-UI-038 — Document tabs equal the open documents

- **Statement:** `reconcile_documents` returns a tree whose document tabs are exactly the open documents, in the order given, and is idempotent.
- **Priority:** must

#### AC-UI-038.1 — Reconcile is idempotent and exact

- **Criterion:** For 10 000 random trees and open lists, the document tabs of `reconcile_documents(t, open, g)` equal `open` as a set with no duplicates, `reconcile(reconcile(t))` equals `reconcile(t)`, and the non-document tabs are unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, reconcile_case, holds(dock.as_set(dock.document_tabs(dock.reconcile_documents(tree(C), open(C), group(C)))) == dock.as_set(open(C)) and dock.has_duplicates(dock.document_tabs(dock.reconcile_documents(tree(C), open(C), group(C)))) == false and dock.reconcile_documents(dock.reconcile_documents(tree(C), open(C), group(C)), open(C), group(C)) == dock.reconcile_documents(tree(C), open(C), group(C)) and dock.non_document_tabs(dock.reconcile_documents(tree(C), open(C), group(C))) == dock.non_document_tabs(tree(C)))).
evidence := sampled(gen.ReconcileCase, 10000).
```

### REQ-UI-039 — The egui_dock conversion is one-to-one

- **Statement:** The boundary maps every tab of a `DockTree` to a distinct egui_dock tab identifier and back, without storing egui_dock state.
- **Priority:** must

#### AC-UI-039.1 — Injective mapping

- **Criterion:** For 1000 random trees, the conversion to egui_dock state yields one tab id per `TabRef`, distinct across the tree, and converting back yields the same tree, with 0 differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, dock_tree)].
forward := [to_egui_dock_state(tree)].
backward := [from_egui_dock_state(forward)].
expect := [tab_ids_per_tab_ref == 1, tab_ids_distinct_across_tree == true, backward == given, differences == 0].
samples := 1000.
```
