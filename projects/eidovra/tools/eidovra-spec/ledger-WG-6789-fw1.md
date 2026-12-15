# Ledger WG-6789, branch fw1: review of the formalisation of the UI criteria

The choices, kept questions and counts of the eight review groups follow the decisions below, one fragment each (headed `Fragment:`).

Decisions common to all groups:

| Id | Readings | Choice | Text |
|---|---|---|---|
| ui.grid_drawn | two or three arguments | `ui.grid_drawn(Zoom, Scale)`; AC-UI-505.3 uses `ui.grid_drawn_at_ui_scale(Zoom, Scale, UiScale)` equal to it for u in {0.75, 1.00, 1.50} | AC-UI-505.1 and 505.3 |
| screenshot goldens | `max_channel_diff(2)` or with the 0.5 % share | `golden := stored_golden_image(workspace(W), Size)`, `tolerance := pixel_share_over(0.5, max_channel_diff(2))`; the mockup sentence is not part of the check | the criterion text; TEST-UI-651 (workspaces/index.md line 327) defines the test but no file set |
| AC-UI-512.1, 512.3 | `== true` flags | replaced by observed values (array.all over the commands, notifications list, preview value) | second look by the coordinator |

## Follow-up (branch fw1-followup): reversible kept questions adopted

| Id | Readings | Choice | Text |
|---|---|---|---|
| Stored goldens (AC-UI-303.1, 310.1, 310.2, 335.1, 350.1, 369.1, 385.1, 400.1, 403.1, 415.1, 441.1, 456.1) | name a golden file, or restate as a unit check | `golden := stored_golden_image(criterion("<id>"))`, the image named by one rule in verification/test-data.md section 1.2 (`goldens/ui/criterion/<id lower case, "." as "-">.png`); the geometry the criterion states is kept as `expect`; AC-UI-369.1 keeps its 1 px tolerance as `max_pixel_offset(1)` | test-data.md section 1.2 |
| TEST-UI-651 workspace screenshots | no file set named | `goldens/ui/workspace/<workspace id>.<width>x<height>.png`, the three sizes 1920x1080, 1366x768, 1024x640; TEST-UI-651 points to it | test-data.md section 1.2; workspaces/index.md TEST-UI-651 |
| WL ids | no workload named | added to performance/workloads.md: `WL-UI-PALETTE-SEARCH`, `WL-UI-POINTER`, `WL-TREE-10K`, `WL-LIST-64K`, `WL-UI-PLAY-BROWSER`; the counts are the criteria's, the per-element values are derived from `PERF_WORKLOAD_ROOT` like the other workloads (reversible: the derivation rules are the writer's) | workloads.md |
| AC-UI-065.1 | one percentile or two criteria | one `perf_regression` block with `percentile := [95, 99]` and the two bounds `perf.bound_at("HW-A", 95, 2.0)`, `perf.bound_at("HW-A", 99, 4.0)`; "reference native host" is HW-A | mechanical-forms.md section 10.3 (several percentiles); hardware.md section 1 |
| AC-UI-557.1, 557.2 | WL and HW unnamed | `WL-UI-POINTER`, `HW-A` ("the reference machine of performance/", the primary native class), p95, 33.3 ms and 2 ms | hardware.md section 1 |
| AC-UI-210.4, 309.1, 331.1, 727.1 | time on hardware or exact count | `kind := counted`: laid-out rows at most 24, row widgets per frame at most 36, simulation steps at most 480 (per frame at most 8 and 120 after the stall as `expect`); the criteria state exact counts, which do not vary with the machine | mechanical-forms.md section 10.3 (counted) |
| Overscan (AC-UI-331.1, 309.1 and 210.4) | `OVERSCAN_ROWS` 8 (ADR-0964) or `VIRTUAL_OVERSCAN_ROWS` 2 (components) | not a contradiction: two constants of two layers. The panel list and tree window (`panels/common.md` section 9.2 and its constants table, ADR-0964, accepted) uses 8: 20 + 2 x 8 = 36 (AC-UI-309.1, 331.1). The bare Tree component of `components/index.md` (constants table, `VIRTUAL_OVERSCAN_ROWS` = 2) uses 2: 20 + 2 x 2 = 24 (AC-UI-210.4). No text changed | panels/common.md line 472; ADR-0964; components/index.md line 143 |
| AC-UI-336.3 | functional check under perf-regression | Verification word `ui-interaction`, TEST-UI-336 method list changed to match | the criterion states counts and a notice only |
| AC-UI-110.1 | tautology as a Noema statement | Verification word `conformance`: the emitted Rust is evaluated twice and the outputs compared byte for byte; TEST-UI-122 method and count made 10 000 (it said 5000; AC-UI-110.1 and 110.2 say 10 000) | the criterion |
| AC-UI-142.2 | 8 cases against 9 listed | the wind form has five numeric fields with a range (az, el, speed, amplitude, period); "6" changed to "5" so the cases are 1 + 5 + 1 + 1 = 8 | menus-animation-physics-scene.md section 3.1 table |
| AC-UI-842.1 | stopped as not built, or as built and not playing | a stopped simulation is built, neither playing nor paused; sentence added to the data source; the enabled sets are derived from the enable table | sim-controls.md Controls table (Init "not built, or after stop") |
| AC-UI-502.1 and neighbours | `vec_norm`, `point_distance`, `vec_distance` | `v3.distance`, `v3.make`, `v3.zero`, `v3.div` of the guide section 2 (AC-UI-502.1, 505-region zoom anchor, impulse, arrow length) | mechanical-forms.md section 2 |

## Kept as questions after the follow-up (fixture values the text does not determine)

AC-UI-063.1 (which 40 rows and 2 font scales), AC-UI-457.1 (which reference states), AC-UI-012.1 (the 8 window sizes), AC-UI-032.4 (the 200 extents), AC-UI-032.3 and AC-UI-031.1 (rule text), AC-UI-053.1 (counts of sequences and user ids), AC-UI-100.2 (the corpus), AC-UI-207.1 (v0 domain), AC-UI-394.1 (shapes and sizes), AC-UI-674.1 (invalid text), AC-UI-826.1 (the array).

---

## Fragment: application-shell.md

# Ledger WG-6789, branch fw1: review of the formalisation of frontend/application-shell

Each row: criterion, the readings, the choice, the text that decided it.

## Resolved

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-060.1 | 14 rows, or the 8 transitions of section 1 | 8; criterion prose corrected to "8 rows"; exhaustive over the table rows | command-palette.md section 1 lists 8 transitions |
| AC-UI-062.1 | four-part or five-part key | five-part (disabled, score, recency, title bytes, identifier); prose corrected; sortedness plus "disabled never precede enabled" (array.take/array.count) | command-palette.md section 3 |
| AC-UI-124.1 | 49 or 37 row references | 37 (counted in the table of section 4); criterion, block and TEST-UI procedure in testing-coverage.md corrected | panel-registry.md section 4 table |
| AC-UI-032.1 | `first + second + SPLITTER_W == L` for every L, false for L < 5 (avail is 0) | the equation holds for L >= SPLITTER_W; prose of the criterion and of docking.md section 5.2 corrected; the block is stated over `dock.first_fixed`, `dock.avail`, `shell.splitter_w` | docking.md section 5.2, docking-layout.md allocation definitions |
| INV-UI-004 | "shell actions of menus-predicates.md section 5" (that section lists none) | the `ui:` shell actions of the registry; prose corrected | REQ-UI-020 statement |
| INV-UI-005 | purity (tautology) or signature property | signature property: parameters are `app_state`, an explicit time or immutable inputs; purity is by construction | guide rule 6 |
| AC-UI-020.1 | every row names one action, or every row that has an action | rows that have an action (submenu headers and separators name none) | REQ-UI-020 statement, menus-predicates.md section 1 |
| AC-UI-101.1 | exact 150/50 composition or per-payload outcome | per-payload outcome; the generator `gen.PreferenceChangeCase(50)` draws 50 invalid of 200; codes as in the table of `cmd:prefs.set` row 2 | commands-queries.md `cmd:prefs.set` |
| AC-UI-081.2 | no-removal claim in the 100-post scenario only, or every removal | the scenario of 100 distinct posts; `universal` over a generated post run | docs section 2.2 step 4 |
| AC-UI-121.2 | how the 10 targets are drawn | `sampled_each(gen.DropTargetOfWorkspace, 10)` over the 12 presets (ADR-1176 per-stratum) | the criterion's "for each of 10 generated targets ... in each of the 12 presets" |

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-031.1 | TEST-UI-031 says exhaustive over pointer position classes x layout shapes; the criterion says 2 000 generated positions per layout; the expected targets are rows of a table not given as data | state it over the position classes x layout shapes (exhaustive) and add the rows of docking.md section 8.4 as a table | reversible |
| AC-UI-032.3 | the interval `gap_start - 0.5 <= x < gap_end + 0.5` is 6 integers wide for a 5-point gap; "total width 8" is another zone; "12 points" undefined | zone `gap_start - 1.5 <= x < gap_end + 1.5` (8 wide) and "12 integers from gap_start - 4 to gap_end + 6" | reversible |
| AC-UI-032.4 | which 200 requested first-child extents | `p` over a seeded list of 200 values in 0..4096 (add to TEST-UI-032) | reversible |
| AC-UI-012.1 | which 8 window sizes | name them in testing-coverage.md (they are shared with AC-UI-011.1) | reversible |
| AC-UI-063.1 | which 40 rows, which 2 font scales | name the golden set (TEST-UI-120) | genuine unknown |
| AC-UI-065.1 | p95 and p99 in one criterion; no WL- id | split into two criteria, add a WL id for the palette workload | reversible, needs an owner-defined workload |
| AC-UI-100.2 | the "property corpus of testing.md" does not exist | add a refusal-case generator, N cases per command and error | reversible |
| AC-UI-110.1 | determinism as a Noema statement is a tautology | reclassify as `conformance` (emitted Rust equals the reference machine on 10 000 states) | reversible, changes the Verification word |
| AC-UI-142.2 | "8 cases" against nine listed checks (six range fields: az, el, speed, amplitude, period and name?) | the table has five numeric range fields; with five the count is 8; fix "6" to "5" | reversible |
| AC-UI-053.1 | number of edit sequences per workspace; the user ids and attempts | one 100-edit sequence per built-in workspace, `sampled_each(.., 1)`; attempts: 100 generated user ids | reversible |

## Counts

Defects fixed (blocks rewritten): inner `all` over a non-finite type replaced by `array.all`/`array.count`/`array.take` (ADR-1176): 11 (AC-UI-030.1, 040.1, 050.3, 051.1, 090.1, 149.1, INV-UI-001, 002, 006, 007, 121.2); duplicated conjunct and evidence lists merged: 4 (034.1, 036.1, 030.1, 070.1); claim-named predicate replaced by spec limits and functions: 6 (INV-UI-008 `limit.ui_shell_dock_nodes_max`, 070.1 `limit.ui_shell_modal_stack_max`, 081.2 `limit.ui_shell_notification_max`, 032.1 `dock.first_fixed`, 050.1 `ui.invariant` replaced by `ui.invariant_holds`, 025.2 `set.*` removed); prose corrected to the cited table: 4 (060.1, 062.1, 124.1, 032.1); wrong form: 0; weakened or strengthened: 2 (AC-UI-032.1 equation over L < 5 was false as written, AC-UI-101.1 composition); goldens: none in this group needed a tolerance change.
Questions: 18 before, 10 after (8 resolved). Contradictions fixed: 4 (8 against 14, four against five keys, 49 against 37, L below SPLITTER_W).
Invented names (distinct `spec.unknown-*` in application-shell): 105 before, 111 after (the array rewrites name accessors such as `dock.tab_groups`, `ui.menu_rows`).
Names for the other forks to reuse: `dock.first_fixed`, `dock.avail`, `shell.splitter_w`, `ui.invariant_holds(Tree, "INV-UI-nnn")`, `ui.preset(K)`, `ui.live_tree`, `menu.items`, `menu.title`, `limit.ui_shell_*`.

---

## Fragment: interactions-components.md

# Ledger WG-6789, branch fw1: review of the formalisation of UI interactions and components

Files: frontend/interactions/requirements.md, frontend/components/controls.md, numeric-and-curves.md, structure.md. Each row: criterion, readings, choice, text.

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-550.3 | (a) 200 drags per cell, (b) 1600 drags without a per-cell count | (a): `sampled_each(gen.CanvasDragOfCell, 200)` over the eight cells of the finite type `ui.drag_cell`; `drag_target(press, view)` of canvas-drags.md section 1 is the real function. Generator draws drags with a nonzero total delta (the table gives "no command" for a zero delta, the criterion says "issues") | ADR-1176 per-stratum form; canvas-drags.md sections 1 and 2; input-mapping.md 3.2 |
| AC-UI-553.3 | (a) 200 notches per modifier and per (WheelBehaviour, unit) cell, (b) 200 per modifier | (a): six cells, `sampled_each(..., 200)` for Ctrl and for unmodified | input-mapping.md 2.2 "three values by two units give six cells" |
| AC-UI-553.3 | "in an orthographic view the same inputs issue set_zoom": the unmodified wheel with `Pan` or `LinePixelPan` and a `Pixel` delta issues `viewport.pan` (G-30, G-07) | prose limited to the pinch, Ctrl+wheel and the two zoom cells G-03 and G-31 | input-mapping.md 2.2 rows G-03, G-07, G-30, G-31 |
| AC-UI-559.5 | rows 50, 51, 56 cited; the press during a panel gesture is row 47, row 50 is PanelBegin from Idle or Hover | prose now cites rows 51, 47 and 56 | state-machines.md 4.2 rows 47, 50, 51, 56 |
| AC-UI-559.8 | G-01 to G-33 with or without G-24 | every row of section 5 except the withdrawn G-24 (the registry runs to G-35, so "G-01 to G-33" was stale); prose edited | input-mapping.md section 5 (G-24 "withdrawn", G-34, G-35); TEST-UI-629 |
| AC-UI-550.1 | button "5 values" and "640 cases" against `UiButton` of three values (3 x 16 x 4 x 2 = 384) | block kept over the finite types; count left in prose, see Kept as questions | input-mapping.md section 1 (`UiButton`) |
| AC-UI-205.5 | criterion "shows the empty field" against section 5 Errors "shows the value in `error` text and the message" | criterion changed to section 5 | controls.md section 5 Errors |
| AC-UI-203.1 | which build profiles | `ui.build_profile` finite type (debug and release, the two cargo profiles), exhaustive; the diagnostic is the record of `eidovra-ui::diag::record(code, control_id)` | components/index.md section 13 |
| AC-UI-207.8 | (a) one concrete overflowing drag, (b) every overflowing drag | first sentence concrete, second sentence universal over `ui.overflowing_drag` | numeric-and-curves.md 1.2 (non-finite drag result is `v0`) |
| AC-UI-209.1, AC-UI-210.2 | assert the value (focus and expansion) change for every row, or each row's own effect | each row asserts its own effect; Home and End without bounds change nothing | numeric-and-curves.md 1.3, structure.md 2.4 |
| AC-UI-213.3 | every requested position, or the four listed values | every requested position (`universal`), which contains the four values | docking-layout.md 5.2a (the clamp is total, "never panics") |
| structure.md section 11 | edge-case bullet said the boundary is at the midpoint | changed to `min(m1, avail)` | structure.md section 17, docking-layout.md 5.2a "there is no midpoint rule" |
| AC-UI-200.1, 200.2, 202.1, 202.3, 203.2, 204.1, 205.3, 208.1, 210.1, 214.1 to 214.3, 217.2, 221.1 | a golden file to be named, or a measurement of the stated values | the stated values are the reference (`golden := expected_geometry(...)`, `expected_colours(...)`), tolerance `exact`; no stored image exists or is invented | the criteria state every number and token; theme.dark.accent and theme.light.accent are defined in design-system/color.md |

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-557.1, AC-UI-557.2 | no WL- workload id for "10000 scripted pointer events in a 1000-object scene at 60 Hz and 120 Hz" and no id for the threshold (`LATENCY_BUDGET_P95_MS`); hardware "the reference machine of performance/" is HW-A | add a workload `WL-UI-POINTER` to performance/workloads.md and bound AC-PERF ids for 33.3 ms p95 and 2 ms p95 | reversible; needs an owner-named workload |
| AC-UI-210.4 | no WL- or HW- id for the 10 000-row tree; the count "at most 24 laid-out rows" is an exact count (`counted` kind) | add a workload `WL-TREE-10K`; then `kind := counted` with `unit := "laid_out_row"` and `at_most(24)` | reversible |
| AC-UI-207.1 | v0 has no domain (any finite f64, or whole values: with `decimals` 0 the result is rounded, so `v0 + 100` only for whole v0); no sample size | state the domain in the criterion (whole v0 in a range, `sampled(gen.WholeFieldValue, N)`) | reversible |
| AC-UI-550.1 | "button (5 values)" and "640 cases" against `UiButton { Primary, Secondary, Middle }` (384 cases); contexts (4) are not listed anywhere | name the five buttons and four contexts in input-mapping.md, or change the criterion and TEST-UI-580 to the real counts | reversible |

## Counts

Defects fixed by type (about 100 criteria of the two groups): claim-named predicates rewritten over real names or accessors, 16 (AC-UI-553.1, 554.2, 559.5, 560.1, 560.3, 561.1, 562.1, INV-UI-510, 511, 512, 560, 561, AC-UI-201.1, INV-UI-200, 201, 202); weakened intent, 4 (AC-UI-551.1 "or listed chord", 554.2 dropped tautology, 555.4 cancel kinds and 100 per kind lost, 559.4 scenarios fused into one sequence); added assumption or invented term, 3 (AC-UI-559.1 `pencil_or_drag_target`, 559.2, 559.3 list of kinds missing); wrong function name 2 (`f64.is_finite` for `f64.finite`, AC-UI-552.1 and INV-UI-201); golden criteria 16 reshaped (fake `golden := x(...)` functions replaced by the stated values, one per rule above), malformed 0 (specval clean). Questions: 18 in these files, 14 resolved (8 by spec text or ADR-1176, 6 by reading the golden criteria as measurements of stated values), 4 kept. Contradictions fixed: AC-UI-559.5 rows, AC-UI-559.8 range, AC-UI-205.5, structure.md midpoint, AC-UI-553.3 orthographic clause.

---

## Fragment: panels-a-h.md

# Ledger WG-6789, branch fw1, UI panels a to h (agent-*, animation-*, art-*, asset-browser, biomes, brushes, colour*, common*, depth-layers, diagnostics*, document-*, export-settings, force-fields, frame-cel-management, generation-parameters, generator-*, geometry-inspector)

Each row: criterion, the readings, the choice, the text that decided it. All rows are reversible.

## Resolved

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-451.1 | 100 cases in total, or 100 histories crossed with both session states | the cross: `sampled_each(gen.AcceptCaseOfSession, 100)` over the finite session state (100 histories per state, 200 cases); the block states the enable rule, the one envelope with the answer's `expected_head`, and the `err:branch.head_moved` refusal with the head unchanged | the criterion's "crossed with the session open and closed"; ADR-1176 per-stratum form; REQ-UI-451 |
| AC-UI-806.1 | 20 edits that are not clip edits, or 20 clip edits | 20 clip edits, each one `cmd:animstate.set_state`, 20 in total and zero other envelopes | the criterion's first clause "setting the clip of one state sends one set_state" with "zero other envelopes"; controls table, animation-states.md line 36 |
| AC-UI-400.2 | x drawn from the whole range with negative results mapping to no frame, or only x >= 128 | the whole range; `frame_at(x)` is `Some((x - 128) / 16)` for x >= 128 and `None()` below | animation-timeline.md lines 46 to 48: "negative results are not frames" |
| AC-UI-312.2 | the delete adds one undo entry, or the undo adds one redo entry | the delete adds exactly one undo entry; one undo restores the asset with its id | the criterion's words "the undo count increases by exactly one" taken after the delete |
| AC-UI-862.1 | the criterion's "sky band's maximum of 48" against the layout table | prose corrected to "the hills band's maximum of 48"; the sky band is [48, infinity) and the hills band [12, 48). Residual for the owner: the valid value 40 leaves the hills band [40, 48) and the meadow band [0, 12) not contiguous, while the Controls text says ranges must be contiguous; the block follows the criterion (one `cmd:scene.set_layers` for 40) | depth-layers.md layout table and Controls |
| AC-UI-303.2 | second marker also 8 x 8, or another size | 8 x 8; the hit rectangle is the 22 x 22 square of `HIT_MIN` | "two markers" after the first sentence; common.md line 430 (`HIT_MIN` 22) |
| AC-UI-304.4 | Ok variant checked here, or only Refused and NotRunning | only Refused and NotRunning stated; exhaustive over the three variants (Ok has no clause here, its rows are AC-UI-304.3) | the criterion lists expectations for the two variants only |
| AC-UI-305.1 | "no indicator at any tick" over every tick, or only ticks after the answer | every tick (an answered query is not Loading before or after the answer); the repeated tick is a concrete case | common.md section 2 rule 1 (the indicator is a pure function of `(since, last_tick)`) |
| AC-UI-459.1 | ASCII filter (exactly 256 bytes), or any UTF-8 text | any 300-byte text; the result is `str.prefix_bytes(F, 256)`, the longest prefix of at most 256 bytes ending at a character boundary | common.md line 227 and commands-queries.md lines 130 and 143 |
| AC-UI-336.1 | 500 is the sequence length or the number of cases | one generated sequence of 500 wheel events (`gen.WheelEventSequence(500)`, one case); the clamp is 25 to 400 and the step list is from the Pan, zoom table | generator-graph.md lines 55 to 59 |
| AC-UI-355.1 | fixed 20 nodes or 20 generated cases | the three fixed counts concrete; the bounds format checked on 20 generated nodes | the criterion's "zero differences over 20 nodes"; geometry-inspector.md line 26 (3-decimal metres) |
| contradiction | layout drawing of geometry-inspector.md shows bounds with 2 decimals, the rule says 3 | drawing corrected to 3 decimals | geometry-inspector.md line 26 and AC-UI-355.1 |

## Rewrites without a question

AC-UI-300.1 (the claim predicates `view_pure_and_total`, `no_state_write`, `has_domain_typed_field` became the kernel check, assignment to a field of each of the four named state types, and a field of each of the four named domain types, with one static evidence entry per conjunct), AC-UI-302.1, AC-UI-400.3 (the clause "column_w equals the step after each event" had been a zero-argument predicate), AC-UI-814.1 and AC-UI-815.1 (claim-named `rows_in_stated_order_with_status` and `expected_fallback_column` replaced by the three capability ids in order and the three fallback messages of REQ-UI-815), AC-UI-861.1 ("only that parallax changed" is now equality with the fixture partition with the field replaced). Missing area prefix (`ui.`) added to the helper names of AC-UI-410.1, 335.2, 335.3, 336.2, 340.1, 342.3, 429.1, 818.1; the two marker hit tests (303.2, 335.3) use one `ui.marker_hit(ui.marker(X, Y, Size), PX, PY)`.

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-400.1, 403.1, 310.1, 310.2, 303.1, 456.1, 335.1 | golden-image criteria whose text states exact rectangles or sizes but names no reference image | name the golden (a file set under TEST-UI-400, 403, 310, 456 and so on) or reclassify as `unit` over the metrics table, which the text fully determines | reversible, needs the owner (reference not named) |
| AC-UI-457.1 | native render as the reference of the browser render, with "each panel's reference state" unnamed | name the reference state set per panel; then `golden := native_render` with `exact` | unknown fixture |
| AC-UI-309.1 | per-frame maximum of 36 row widgets, or a percentile over frames | name a workload (WL-) and use the `counted` kind with `unit := "row_widget_built"` and `at_most(36)` | unknown workload |
| AC-UI-336.3 | functional check under the word `perf-regression` | change the Verification word to `ui-interaction` (and TEST-UI-336's method list) | reversible spec edit, left to the owner |
| AC-UI-394.1 | "4 shapes x 2 sizes" against the spec's three built-in shapes (Round, Square, Line; editor/pixel-editor/brushes.md line 39) and unnamed sizes | name the matrix or change "4 shapes" to the three of `BuiltInShape` and name two sizes (1 px and 3 px, the sizes of the two named cases) | count contradiction, no cited table |

## Counts

- Blocks and questions reviewed: 124 criteria with a block or a question in these files (about 100 blocks, 22 questions).
- Defects fixed, by type: claim-named predicate 5 (300.1, 302.1, 400.3, 814.1, 815.1); missing area prefix, invented bare names 8 (410.1, 335.2, 335.3, 336.2, 340.1, 342.3, 429.1, 818.1); lost or weakened clause 3 (400.3 column width, 861.1 only-one-field, 304.4/305.1 made explicit); wrong tolerance or golden 0 (no screenshot golden in these files); prose contradiction 2 (862.1, geometry-inspector layout); wrong form 0.
- Questions: 22 in these files; 11 resolved; 11 kept.
- Count contradictions fixed: 1 (862.1: 48 is the hills maximum / sky minimum); 4 versus 3 brush shapes kept (394.1).

---

## Fragment: panels-i-p.md

# Ledger WG-6789, branch fw1, UI panels i to p (ik-targets .. properties-inspector)

| Criterion | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-345.1 | 11 kinds vs nine table rows / ten selectable kinds | 11 cases = the 10 selectable kinds of the table rows plus the nothing-selected state (the table's last row, document sheet); prose of the criterion made explicit, test block written | panels/properties-inspector.md Sheet selection table (lines 40-52), line 220 |
| AC-UI-389.1 | which 64 presses | one run of 64 Right presses from index 0 on a 32-entry palette (two full wraps; includes 15 to 16 and 31 to 0); focus sequence is `(I + 1) rem 32` | 64 = 2 x 32 entries; rule "Arrow keys move focus one cell and wrap rows" (REQ-UI-389) |
| AC-UI-449.1 | which 20 records | generated error-outcome records, 20 cases, outcome column equals the error code of each | `sampled(gen.ErrorAuditRecord, 20)`; the criterion constrains only records with outcome `error` |
| AC-UI-440.1 | one window or every window | every window of 100 frame times (`universal`), nearest rank so the k-th percentile is the k-th sorted value (1-based, index k-1) | panels/performance-profiling.md line 30 "Percentiles are nearest-rank" |
| AC-UI-380.1 | block omitted the counts clause | block now states both clauses: sorted by name and each count equals the parts `qry:material.get` reports (`material.parts_reported`) | the criterion |
| AC-UI-384.1 | block added `preview_is_gpu == false` | removed (it comes from the REQ statement, not the criterion) | the criterion |

## Kept as questions

| Criterion | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-826.1 | the array (index 6 = 14, index 0 = 0, others summing to 486) is one unnamed fixture, or every such array | name a fixture of 32 entries with 16 used (the layout of palette-usage.md shows it) and make the block concrete; the used count is then the number of nonzero entries | reversible, fixture unnamed |
| AC-UI-385.1 | no golden image named for the palette grid | name the reference render (or state the check as the swatch-position formula, a unit criterion) | reversible, golden unnamed |
| AC-UI-369.1 | no golden image named for the arc preview | same | reversible, golden unnamed |
| AC-UI-441.1 | no golden render named for the budget line | same | reversible, golden unnamed |

## Counts

- Defects: dropped clause 1 (AC-UI-380.1); added assumption 1 (AC-UI-384.1). No claim-named predicate or duplicated shell name found that a real definition could replace (panel view-model functions have no spec definition; they stay named holes). No ADR-1176 form applied: no per-stratum, share or counted criteria in these files.
- Questions: 17 files; 8 opened as `?` by the writer in the group, 4 resolved (AC-UI-345.1, 389.1, 449.1, 440.1), 4 kept.
- Contradictions fixed: 1 (AC-UI-345.1, eleven vs the table).

---

## Fragment: panels-q-z.md

# Ledger WG-6789, branch fw1: review of the UI panels q to z (recovery to variations)

Files: recovery, reference-scenes, render-bindings, revision-history, scatter-rules, scene-hierarchy, scene-settings, selection-properties, sim-controls, sim-timeline, skeleton-hierarchy, skin-weights, surface-inspector, terrain, tilesets, tool-options, transform-inspector, variation-set, variations (of `spec/frontend/panels/`). 68 criteria: 13 formal, 51 test, 4 questions kept after review (was 6).

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-351.1, 351.2 | question: which generator, is 100 000 the case count | not a question: the generator is invented by the guide's rule 6 (`gen.EulerDegBand(Lo, Hi)`, a band of \|theta_y\| in [Lo, Hi)) and the counts are the criterion's (100 000, 10 000); 351.2 also states "the ordinary branch is used" as `1 - \|s\| >= 1e-12` | transform-inspector.md Rotation convention (branch condition `1 - \|s\| >= 1e-12`), AC text |
| AC-UI-351.3 | tooltip equals "Gimbal lock" or begins with it | begins with it (`str.slice(..., 0, 11)`): the specified tooltip is "Gimbal lock: the Z and X angles combine; Z is shown as 0" and the criterion names the lead words only | transform-inspector.md line 57 |
| AC-UI-351.x | the round trip uses invented `euler_from_quat`, `round_trip_max_error`, `euler_deg(...)` | one pair of helpers named after what they compute: `ui.quat_of_euler`, `ui.euler_of_quat`, `ui.quat_max_component_diff`, `ui.euler_sin_y`, `ui.gimbal_tooltip`; they are the formulas of the Rotation convention section | transform-inspector.md lines 28-60 |
| AC-UI-430.1, 434.1 | rows and note as unprefixed helpers; note shown as two functions | `view.history_*` helpers (the `view.` prefix of `view.palette_footer`); the note is one `option(str)`: `Some(text)` or `None()` | palettes.md line 242; REQ-UI-434 |
| AC-UI-840.1 | each envelope is the whole rule | `each_envelope == cmd:scatter.rule_update(whole_rule("pines"))` replaces the claim-named `each_envelope_is_whole_rule` | scatter-rules.md |
| AC-UI-332.1 | other fields "equal authored values" | equal the value read from `qry:scene.objects` for that object id, as the criterion says | criterion text |
| AC-UI-859.1 | `each_section_sends_its_own_group` | removed: it is the REQ statement, not the criterion; "eight sections" is the eight rows of the panel layout (seven editable sections and Delete scene) | scene-settings.md layout |
| AC-UI-360.1 | `indented_14_per_depth` is a claim name | `array.all(rows, R => indent_px(R) == 14 * depth(R))` | criterion "14 px x depth" |
| AC-UI-363.1, 418.1 | dry run precedes removal | one dry-run envelope per operation and no real envelope before its own dry run | criteria text |
| AC-UI-876.2 | line "terrain.elevation_invalid " + message | prefix compared with the U+2014 separator of the criterion | criterion text |
| AC-UI-419.1 | envelope named by a string | `cmd:tileset.set_properties(tile_size(N))` (the command of the controls table) | tilesets.md line 47 |
| AC-UI-464.1 | translation row as numbers | the displayed strings "1.000", "2.000", "3.000" | criterion text |
| AC-UI-854.1 | `==` inside a constructor argument | `other_fields_unchanged()` | criterion text |
| AC-UI-841.1 | typo (space before `]`) | removed | |

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-331.1 | functional and counted check with no WL- workload or HW- id; OVERSCAN_ROWS is 8 in ADR-0964 (gives the criterion's 36) but `VIRTUAL_OVERSCAN_ROWS` is 2 in components/index.md (gives 24) | name a workload for 65 536 objects and make it `kind := counted` with `unit := "row_widget"`, `threshold := at_most(36)`; settle 8 or 2 (the criterion's 36 follows 8) | reversible |
| AC-UI-842.1 | a stopped simulation is 'not built' or 'built and not playing'; the table has no 'stopped' state | reading (b): stopped is built and not playing, since Init is enabled "after stop" in addition to "not built", which only makes sense if stop is not 'not built'; then add a 'Stopped' row to the table | reversible |
| AC-UI-350.1, 415.1 | golden image named by no file | no `TEST-UI-` of these panels names a golden; recommend replacing "golden" by a check of the rendered text and of the cell rectangles (ui_interaction), or naming the reference file | reversible |

## Counts

Defects: weakened or added intent 3 (AC-UI-859.1 added claim; AC-UI-351.3 tooltip equality stricter than the text; AC-UI-332.1 other fields), claim-named predicate 5 (AC-UI-360.1, 363.1, 418.1, 840.1, 854.1), unprefixed or non-real names 5 (AC-UI-430.1, 434.1, 351.x, 419.1), wrong value type 1 (AC-UI-464.1), malformed 1 (AC-UI-841.1 spacing), other 1 (AC-UI-876.2). Golden: no goldens with a block in this group. Formal blocks reviewed 13, test blocks reviewed 51.
Questions: 6 at the start; 2 resolved (AC-UI-351.1, 351.2 became blocks); 4 kept. Contradictions: 1 found and not fixable by the table (OVERSCAN 8 versus 2), recorded in AC-UI-331.1.

---

## Fragment: viewport-mockups-accessibility.md

# Ledger WG-6789, branch fw1: review of the formalisation of UI viewport, mockups and accessibility

Each row: criterion, the readings, the choice, the text that decided it. All rows are reversible; no question is kept.

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-500.4 | 200 rectangles as one sequence at one scale, or each rectangle at each of three scales | 200 scripted rectangle sequences run at each scale in {1.0, 1.25, 2.0}: `sampled_each(gen.PanelRectRunAtScale, 200)`, 600 runs; "the previous one" is the previous step of the same run | the criterion lists the scales as a set beside the rectangles; ADR-1176 per-stratum form |
| AC-UI-501.7 | structural clause "the ease is a field of UiState.viewports, not of the boundary" as a value check or a repository check | repository check: a second conjunct with `static(...)` on the type definitions; value clauses sampled over 200 scripts; "reduced motion on stores no ease" is a field of the generated case | viewport/state.md section 1.1 (`ease: Option<ViewEase>` in `ViewportState`) |
| AC-UI-520.3 | same question for `TiledDisplay` | same: `static` on the type of `ViewportState`, 200 sampled cases for the value clauses | viewport/state.md section 1.1 (no `TiledDisplay` field) |
| AC-UI-505.3 | `ui.grid_drawn` with two or three arguments | `ui.grid_drawn(Zoom, Scale)` everywhere; the independence of the UI scale is `ui.grid_drawn_at_ui_scale(Zoom, Scale, UiScale)` equal to it for the three `u` | coordinator decision; accessibility/ui-scaling.md section 1 (grid rule uses `s` only) |
| AC-UI-505.2, AC-UI-506.2 | verification `golden-image` with no stored image: a stored golden, or a geometric check | `golden_image` block whose `golden` is the rule itself (`integer_raster_boundaries(Grid)`, an overlap count of 0), `tolerance := exact`; the verification word is kept | the criteria state the expected value (integer raster coordinate, zero overlapping device pixels) |
| AC-UI-507.1 | one buffer of 1000 covered pixels, or 1000 cases of one pixel | one buffer of 1000 random covered pixels per case; the statement is over pairs of pixels of the buffer, so a one-pixel case cannot state monotonicity; the criterion gives no number of buffers, so `sampled(gen.CoveredDepthBuffer(1000), 1)` | the criterion's own words; recommendation to the owner: state how many buffers |
| AC-UI-508.1 | which sprite | the sprite is part of the generated case (`viewport.isolation_on_sprite_case`) | the criterion compares "the layer property table of the sprite" |
| AC-UI-510.4 | count of the cache clause | the same 2000 generated cases carry the cache key and the three key parts (inner `all` over the finite `viewport.edge_cache_key_part`) | the criterion is one sentence ending "Zero violations" |
| AC-UI-510.3 | `cue_table_row_count(K) == 1` | `>= 1`: "has a row", "zero missing rows" | the criterion |
| AC-UI-511.6 | `delta` | the drag angle, a field of the generated case; the worked example (120 degrees from +X) is a `concrete` second conjunct | viewport/manipulation.md section 2.1 (drag, worked example) |
| AC-UI-515.2 | golden image of a 3-pixel selection not named | golden is `stored_golden_image(fixture("3-pixel selection"))`, tolerance exact ("Zero differences"), the two pass colours are an expectation | the criterion |
| AC-UI-516.7 | Single or Multi per case | one item Single, three items Multi; a variant mixed with a Node gives `None` with `GizmoMixedSelection`, except `Node` itself (two stored nodes are one kind: Multi); empty selection with a pixel selection `Single(PixelSelection)` is a concrete conjunct | viewport/gizmo-attachment.md sections 1 and 2 rule 4 |
| AC-UI-519.3 | count of the `pixel_at` clause | 200 cases as well, own generator | the criterion's single "Zero violations" |
| AC-UI-601.3 | direction of Shift+Tab | the reverse of the order of section 2, both over the 200 layouts of AC-UI-601.1, from each region, each control once per cycle | keyboard-focus.md section 2; application-shell/menus-predicates.md line 297 ("same path, reversed") |
| AC-UI-602.4 | time sequence | each case carries the update times of the description; the window is `SR_DESCRIPTION_THROTTLE_MS = 250` | accessibility/index.md line 103; screen-readers.md line 36 |
| AC-UI-602.5 | the 200 scripted manipulations | each has 40 preview moves and one release; the "preview produces none" clause is `announcements_during_preview == 0` | accessibility/screen-readers.md section 3 |
| AC-UI-603.2 | reason text | state `Degraded`, reason `ADR-0979`, message the verbatim string of screen-readers.md section 4.2 | platforms/capability-matrix.md line 60 (message on Linux and browsers); screen-readers.md section 4.2 (TEST-UI-618 compares the shown text) |
| AC-UI-604.3 | tautology; "never persisted" | the focus-ring decision equals `keyboard_modality`; a focus move sets it, a pointer press clears it; "never persisted" is a `static` conjunct over the persisted types | keyboard-focus.md section 5; application-shell/focus-and-keyboard.md line 159 |
| AC-UI-605.1 | 0.10 after each simulation or any; where 0.02 is measured | for each set and each of the three deficiencies, after simulation; plus equal base colours and equal cues fail | accessibility/colour-blind.md section 6.3 |
| AC-UI-605.2 | two or three compare categories (count contradiction) | two: Compare difference (colour-channel and alpha-only cues) and Compare unchanged; the criterion prose is changed to say so | colour-blind.md section 2.2 lines 96-97, section 7 Compare row |
| AC-UI-607.2 | six scales or the range | the six scales of REQ-UI-607 | the requirement statement; ui-scaling.md section 2 |
| AC-UI-608.2 | the arrow clause population | each case carries a zoom or pan transition and an arrow press (Shift or not) afterwards, 1000 cases | keyboard-focus.md section 3.1 ("a move adds 1 or 8 to a raster index and clamps") |
| AC-UI-504.2, 503.2, 508.2, 517.2, 519.3, INV-UI-503 | helper functions standing for commands and queries | `cmd:viewport.set_perspective`, `cmd:viewport.set_view`, `qry:viewport.get`, `qry:viewport.hit_test`, `qry:viewport.pixel_at`, `map.has(viewports(State), Panel)`, `limit.ui_vp_sync_members_max` | viewport/commands.md decision tables |
| AC-UI-504.2 | "accepts exactly" | acceptance (`not_err`) and refusal conjuncts added; the writer only stated refusal | the criterion |
| AC-UI-501.8 | `device_edge_start(I, Z, U)` passed `U` as the scale | four arguments `(I, Z, S, U)` compared with `U = 1.00` | the criterion |
| naming | `capability_report.linux` | `capability_report.native_linux` and `capability_report.browser`, after `capability_report.native_windows` | platforms/capability-matrix.md |

## Kept as questions

None.

## Notes for the owner

- The golden file set of TEST-UI-651 is not enumerated in the specification; this group has no screenshot golden criterion.
- AC-UI-520.1 is "50 canvas sizes and 50 viewport rectangles" per mode: the block draws 50 of each and does not say whether they are paired or crossed.

## Counts

- Blocks reviewed: viewport 87 (84 blocks, 21 questions before), accessibility 21 blocks, mockups 5 blocks (inspection, unchanged but for one name).
- Defects by type: weakened or changed intent 6 (AC-UI-504.2 acceptance missing, AC-UI-501.8 wrong argument, AC-UI-510.3 `== 1` strengthened, AC-UI-520.1 canvas size range 1 to 256 dropped, AC-UI-518.2 `&` inside `holds`, AC-UI-510.5 `=>` inside `holds`); claim-named or tautological predicate 7 (AC-UI-503.3 `only_projection_and_perspective_hold_view`, AC-UI-508.2 `read_after_delete_is_ok`, AC-UI-500.1 comparison of two undefined constants, AC-UI-516.2 `snap_error_max`, AC-UI-501.7 and AC-UI-520.3 structural clauses, AC-UI-604.3); duplicated or ignored real name 9 (the `cmd:` and `qry:` rows above); wrong form or malformed 5 (AC-UI-604.2 inner `all` over a non-finite type, AC-UI-505.2, AC-UI-506.2, AC-UI-520.1 status line `or`, AC-UI-504.3 expect); golden 3 (AC-UI-515.2, AC-UI-505.2, AC-UI-506.2).
- Questions: 21 resolved from spec text, 0 kept. Count contradictions fixed: 1 (AC-UI-605.2, three listed, two stated: prose changed to the table).
- Distinct undefined names in these three directories (translator holes): 94 before, 110 after. The increase is the rewrite of 21 questions into blocks over functions of their own.

---

## Fragment: workspaces-1.md

# Ledger WG-6789, branch fw1, workspaces part 1: animation, art-direction, asset-variations, criteria, export-compilation, geometry-editing, index

Each row: criterion, the readings, the choice, the text that decided it. All rows are reversible.

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-716.2 | the PingPong half has no clip duration: fixed duration or any duration | any duration `D > 0` and any start playhead (`time.pingpong_tick_case`): a tick of 3000000 us fires the event at 0 exactly at the multiples of `2 * D` in `(p0, p1]`, i.e. once per forward pass and never on the reverse pass; the Loop half is concrete (`time.moments_loop(0, 1000000, 900000, 1100000) == [1000000]`) | animation/time.md section 5.2 (`PingPong`: fires at `m = n * 2D + e`) and the real `time.moments_pingpong`; the criterion's "once per forward pass" holds for every `D` |
| AC-UI-654.1 | heights 640 to 1080 in steps of 16 never reach 1080: stop at 1072, or include 1080 | heights 640, 656, ..., 1072 and then 1080 (the stated upper bound is included); the prose now says so | the criterion's "from 1024x640 to 1920x1080"; 1080 is also a reference size; widths 1024..1920 step 16 end exactly |
| AC-UI-712.1 | 1000 ticks simulated, or the per-tick rule | per-tick rule with the real `time.tick_dms` and `time.tick_delta`, times 1000 (every tick is 16 ms, below the 1000 ms cap) | animation/time.md section 5.1 block `time.tick` |
| AC-UI-716.3 | "250 ms late": a late tick of 16 + 250 ms against a punctual 16 ms | `time.tick_dms(266, 0)` against `time.tick_dms(16, 0)`; the Once and `MAX_PLAYHEAD_US` claims use `time.tick_end` over a generated case (`time.tick_end_case`) | animation/time.md section 5.3 and block `time.tick` |
| AC-UI-653.1 | `qry:workspace.get` reports "state `Default`" but `WorkspaceLayout` (workspaces-presets.md section 1) has a `modified` flag and no state | block follows the criterion and `index.md` section 3 (derived state `Default`/`Customised`/`Invalid`) through `ui.workspace_state`; the two documents disagree on the shape of the result (see Kept as questions) | workspaces/index.md line 109; workspaces-presets.md section 1 |
| AC-UI-651.1 | table of 12 rows = `ui.layouts` map | `map.get(ui.layouts, K) == ui.preset(K)` for each `preset_id`, INV-UI-001..008 as the shell's AC-UI-050.1 does, row count 12 and the set of keys equal to the twelve ids of `index.md` | workspaces-presets.md section 2 and `ui.layouts` block; AC-UI-050.1 |
| AC-UI-659.1 | which built-in title | the title "Pixel editing" (first row of workspaces-presets.md section 2); the 33rd and the 9th presets use `ui.state_with_user_presets(32)` and `ui.state_with_user_presets_of_one_workspace(8)` against `cmd:workspace.save_preset` | commands-queries.md cmd:workspace.save_preset table rows 1 to 3; limits 32, 8, 40 |
| AC-UI-656.2 | the `Mod+Alt` alternatives: allowed to be unbound or must be bound to next/previous document | must be bound to next or previous document ("are bound in the `browser` profile only to next and previous document"); the writer's `none()` alternative removed | the criterion's last sentence |
| INV-UI-651 | "non-negative rectangles": all of x, y, width, height or width and height | width and height of every rectangle of `ui.layout` at the three window sizes | the invariant's own words; a rectangle is non-negative when its extent is |
| golden criteria (AC-UI-710.2, 750.2, 680.2, 760.2, 690.2) | tolerance `max_channel_diff(2)` plus a share clause, or the criterion's share rule | `tolerance := pixel_share_over(0.5, max_channel_diff(2))`; the golden is `stored_golden_image(workspace(W), Size)`; the mockup "design reference" term is removed; "the golden's region rectangles equal the tables" is `golden_region_rects == section_2_rects` for all three sizes | the criterion text; mockups/index.md ("the golden images (TEST-UI-651) are the pixel oracle; the SVG is the design reference") |
| AC-UI-651.2 | the golden of every workspace and size | `golden := stored_golden_image(workspace(W), Size)`, `tolerance := exact` (zero points on every edge) | the criterion |
| AC-UI-692.1 | REQ also says "emits nothing" | `commands_emitted == 0` removed (the criterion states positions and history head only); bit-for-bit as `bytes_equal` | the criterion |
| field entry criteria (AC-UI-752.1, 752.2, 681.1, 682.1, 693.1) | one helper per field (`ui.enter_*`) | one family over the drafts as text: `ui.field_command_ids`, `ui.field_command_arg`, `ui.field_command_values`, `ui.field_error`, `ui.field_shown`; drafts are strings ("NaN" is the text of the NaN draft) | panels/common.md section 4.3 (draft text that does not parse shows `err:panel.invalid_number` and sends no command) |

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-653.1 / index.md section 3 | `qry:workspace.get` returns a derived state (`Default`, `Customised`, `Invalid`) per workspaces/index.md, but `WorkspaceLayout` of workspaces-presets.md section 1 carries only `modified: bool` | add `state` to `WorkspaceLayout` (the criterion and index.md agree) or word the criterion as `modified == false` | hard (public query result shape); the block follows the criterion |
| golden file set (all workspace golden criteria) | TEST-UI-651 is defined (index.md) but names no file set; the stored golden of workspace W at size S has no path or naming rule | define `stored_golden_image(W, S)` as a file of the test data and name it in verification/test-data.md | reversible, needs the owner (unnamed fixtures) |

## Counts

- Blocks reviewed: 85 (animation 14, art-direction 15, asset-variations 12, criteria 14, export-compilation 14, geometry-editing 13, index 3; the two earlier question lines became blocks).
- Blocks rewritten: about 60 (the rest were kept as written).
- Defects by type: claim-named predicate or boolean in `expect` (`region_rectangles_equal_section_2`, `..._match_mockup`, `hashes_unchanged_count`-style, `encodings_equal == true`) 38; golden (design-reference term, shortened tolerance) 5 + 5; weakened or changed intent (656.2 optional `none()`, 692.1 added "emits nothing", 654.1 range, tolerance share lost in goldens) 4 + the golden tolerances; malformed (716.3 `and` between statements, `Same(..)` lambdas in 656.1 and INV-UI-652, lower-case constructors `none()` and `next_document()` in 656.2) 5; invented names where a real definition exists (712.1, 716.3, 651.1, 653.1, 659.1, 696.1, INV-UI-651) 7; wrong or unnecessary guard 0.
- Questions: 2 of 2 resolved (AC-UI-716.2, AC-UI-654.1); 2 follow-up questions kept in the table above (not criterion `?` lines).
- Contradictions fixed in prose: AC-UI-654.1 (height range made explicit).

---

## Fragment: workspaces-2.md

# Ledger WG-6789, branch fw1, UI workspaces part 2: material-palette, mcp-activity, physics-experimentation, pixel-edit, procedural-synthesis, scene-composition, skeletal-rigging

Each row: criterion, the readings, the choice, the text. All rows are reversible.

| Id | Readings | Choice | Text |
|---|---|---|---|
| golden criteria AC-UI-660.2, 670.2, 700.2, 720.2, 730.2, 740.2, 770.2 | which stored file is the golden; is the mockup a check | block written: `golden := stored_golden_image(workspace(id), Size)`, `tolerance := pixel_share_over(0.5, max_channel_diff(2))`, `expect` the golden's region rectangles equal section 2 (`section_2_rects`); the mockup sentence is design guidance (mockups/index.md "the SVG is the design reference") and is no longer a term. The writer's `max_channel_diff(2)` alone dropped the 0.5 % share (stricter than the criterion). The set of stored golden files is not enumerated by the spec: reported to the owner | workspaces/index.md TEST-UI-651 (defined, method golden-image, no file set); mockups/index.md ("The golden images of the workspace documents (TEST-UI-651) are the pixel oracle at each size") |
| AC-UI-722.1 | which values of the 10 s run are compared at 30 and 144 Hz | the displayed time at every frame of the scripted run equals `time_text(step_index, 120)` at both display rates (finite type of two rates, `exhaustive`); the concrete 360 -> "3.000 s" stays | section 7.1 "simulation time is step_index / step_rate"; the stronger per-frame reading implies the end-of-run reading |
| AC-UI-671.2 | which Tick times lie below 450 ms; boundary effect in or out | every integer `now` in 0..449 (finite type, `exhaustive`); the boundary evaluation stays in the claim because the criterion states it | section 7 and the criterion's own last sentence |
| AC-UI-742.1 | terrain, position generator, tolerance kind | generated terrain-and-position case, 20 samples (the text's count), absolute difference at most 1e-9 m against `qry:terrain.sample` | scene-composition.md section 7 "bilinear sample, ADR-0704 ... computed by qry:terrain.sample" |
| AC-UI-745.1 | export request or canonical render request | both kinds, each compared with its own pre-change output as golden, tolerance exact (the criterion says byte for byte and equal hashes) | the criterion; REQ-UI-745 |
| AC-UI-703.1 | tolerance for the class approximate | no tolerance: the radian values in parentheses are informative roundings; the bound is 1.5 rad compared on the converted value (`rad = deg x pi / 180`) | skeletal-rigging.md section 4; REQ-UI-703 "refused when it exceeds 1.5 radians" |
| AC-UI-705.1 | one vertex or every six-bone vertex; ties | every vertex with six weighted bones (`universal`); "the four largest" stated as every listed weight at least every unlisted weight, so ties need no rule | REQ-UI-705 "never shows more than four influences per vertex" |
| AC-UI-663.1 | which are the mask tools of section 8 | the eight `cmd:mask.*` commands of the section 8 table (rectangle, ellipse, lasso, polygon, magic wand, select by colour, deselect, move) | REQ-UI-663 "every selection action of this workspace is a cmd:mask.* command" |
| AC-UI-668.1 | "each of the 23 tools other than Tile draw"; which commands "have a button" | count contradiction settled by the section 3 list (23 slots including Tile draw): prose changed to "22 tool buttons other than Tile draw"; commands with a button or toggle in the section 8 table: layer.create, layer.set_properties, frame.create, frame.play, frame.stop, onion.set, viewport.set_zoom | pixel-edit.md section 3 ("the strip has exactly 23 buttons"), section 8 |
| AC-UI-733.1 | error code names | `palette.entry_in_use` (the writer wrote `palette.index_in_use`, which no spec defines) | raster/palette.md apply_remove; frontend/panels/palette-remap.md |
| AC-UI-736.1 | error code of Add at 256 | `palette.size_limit` (the writer wrote `palette.full`) | raster/palette.md `apply_add` row |
| AC-UI-675.1 | criterion or REQ | followed the criterion: 60 finished jobs show exactly 50 rows; a running job appears above all finished rows. The writer added the running job to the first clause and counted finished rows only (the REQ's reading) | the criterion text |
| AC-UI-773.1 | reasons for the 5 cases | "target has diverged" for target head not equal and not ancestor, "not connected", "promotion not permitted by policy"; the writer's `section_7_3_reason(C)` named no reason | mcp-activity.md section 7.3 |
| AC-UI-775.1 | which interactions | the five of REQ-UI-775 (filter, compare, sync, slider, session selection) | REQ-UI-775 statement |
| AC-UI-665.1 | which controls | the six of REQ-UI-665 | REQ-UI-665 statement |
| AC-UI-661.1 | strip order as `[0..22]` | the order is `array.tabulate(23, ws.pixel_edit.tool_label)`, the section 3 list; Tile draw is slot 20 | pixel-edit.md section 3 definitions |

## Kept as questions

| Id | Readings | Recommendation | Kind |
|---|---|---|---|
| AC-UI-727.1 | perf-regression needs a workload, hardware, percentile and threshold; the text names none (no WL id), only the counts 480, 8 and 120 | add a `WL-` id for the 60-frame browser play run and write `counted` with `unit "step"` and bounds at_most(480), at_most(8) per frame, exact(120); no hardware | reversible, needs a new workload id |
| AC-UI-674.1 | one example text with a syntax error (concrete) or every unparsable text (generated, sample size unstated); the fixture text and the SYN parse-error code are unnamed | a generator `gen.InvalidEidosText` with a stated sample size, and the SYN parse-error code named in synthesis | genuine unknown (fixture) |

## Counts

- Defects found, by type: claim-named predicate or `== true` flag in expect/statement 21 (examples AC-UI-701.1, 731.1, 735.1, 738.1, 773.1, 776.1, 778.1); wrong error code 2 (733.1, 736.1); golden tolerance dropped the 0.5 % share and mockup term from the check 7 (the 7 golden criteria); intent changed 3 (675.1 followed the REQ, 661.1 vacuous order list, 773.1 reasons missing); added assumption 2 (731.1 `commands_emitted_only`, 726.2 `request_payloads_carry_at_step` as an input); vacuous 1 (661.1); region name differing from the table 1 (physics 720.1); no wrong form and no malformed block found.
- Questions: 10 resolved (722.1, 671.2, 742.1, 745.1, 703.1, 705.1, 663.1, 668.1, and the golden questions 660.2 to 770.2 counted as one rule), 2 kept (727.1, 674.1).
- Contradictions fixed: 1 (AC-UI-668.1, 23 against 22).
- The 13 criteria of skeletal-rigging.md that the translator once read as prose translate as claims after the merge; none is `spec.criterion-is-prose`.

## Owner decision (2026-12-12, ADR-1178): AC-UI-653.1

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-UI-653.1 | (a) a `state` field on `WorkspaceLayout`; (b) computed from `modified` and a validity check; (c) two-valued answer | (a), owner decision. `WorkspaceLayout.state: WorkspaceState` (`Default`, `Customised`, `Invalid`), derived by `ui.workspace_layout_state(State, W)` and never stored, so `UiState`, `Preferences`, the preference file (schema 1) and the layout file format do not change and no fixture or golden names the layout shape. The block reads `state(...)` and `tree(...)` of `ui.layout_of`; the earlier block compared a `WorkspaceLayout` with a `DockTree` and used `ui.workspace_state`, renamed because `panel-registry.md` AC-UI-121.2 uses that name for something else | ADR-1178; workspaces-presets.md section 1 (table of how each command sets the state); workspaces/index.md sections 7 and 10 |
