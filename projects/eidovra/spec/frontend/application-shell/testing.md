# Application shell: invariants and tests

Owner: UI. Invariants `INV-UI-001` to `INV-UI-009` and test identifiers are defined in §3. Each test
names the acceptance criteria or invariants it verifies and one method from the list of `traceability/identifiers.md` §5. Golden
images of the shell chrome and the ui-interaction harness are run by the verification area (VER); this file names what they must show.

Test strategy under ADR-0015: the view functions and the tree operations are emitted by Noema, and their Rust is checked by agreement with
Noema's reference machine on the same inputs (VER). The tests below are the shell's acceptance checks on the emitted code and on the trusted
runtime; the property tests name the inputs, and no test names a Rust lint as its check.

## 1. Invariants

### INV-UI-001 — Dock node identifiers are unique

- **Statement:** Every `NodeId` in a tree (root, floating windows and their groups) is unique and non-zero, and `next_node_id` is greater than every one of them.
- **Verification:** property

```formal
statement := all(T, dock_tree, holds((\+ array.has_repeat(dock.node_ids(T))) and array.all(dock.node_ids(T), N => N \== 0 and N < next_node_id(T)))).
evidence := universal.
```

### INV-UI-002 — A tab reference lives in one group

- **Statement:** A `TabRef` appears in at most one tab group of the tree, across the root and all floating windows; a panel therefore appears in at most one group.
- **Verification:** property

```formal
statement := all(T, dock_tree, holds(array.all(dock.tab_refs(T), R => dock.groups_containing_tab_ref(T, R) =< 1) and array.all(dock.panel_ids(T), P => dock.groups_containing_panel(T, P) =< 1))).
evidence := universal.
```

### INV-UI-003 — Exactly one focus owner

- **Statement:** Exactly one `FocusRegion` is set in `UiState::focus` while any region is visible, and that region has a focusable element.
- **Verification:** property

```formal
statement := all(S, ui_state, holds(ui.any_region_visible(S)) => holds(ui.focus_set(S) and ui.region_has_focusable(ui.focus_region(S), S))).
evidence := universal.
```

### INV-UI-004 — Every menu row names an existing command

- **Statement:** Every menu row whose action is a command names a command in the registry with the stated payload type, and every row whose action is a shell action names a `ui:` shell action that exists in the registry (REQ-UI-020).
- **Verification:** static-analysis

```formal
statement := all(S, app_state, holds(array.all(ui.menu_rows(S), R => (ui.row_action_kind(R) \== Command() or ui.registry_has_command(ui.row_action(R), ui.row_payload_type(R))) and (ui.row_action_kind(R) \== ShellAction() or ui.registry_has_shell_action(ui.row_action(R)))))).
evidence := static("the menu tables of the four menu files against the registry (TEST-UI-111)").
```

### INV-UI-005 — View models are pure

- **Statement:** Every `view_*` function and the palette search take only `&AppState`, an explicit time where stated, and immutable inputs, and return the same value for the same inputs.
- **Verification:** property

```formal
statement := all(F, ui.view_function, holds(array.all(ui.parameter_types(F), T => T == app_state or T == ui.explicit_time or ui.is_immutable_type(T)))).
evidence := universal.
```

### INV-UI-006 — Split ratio and children

- **Statement:** A split's `size` is `FirstFixed(p)` or `SecondFixed(p)` with `p` in `120..=4096`, `SecondFit`, or `Permille(p)` with `p` in `50..=950`, and both children are non-`Empty`.
- **Verification:** property

```formal
statement := all(T, dock_tree, holds(array.all(dock.split_nodes(T), N => ((dock.size_kind(N) == FirstFixed() or dock.size_kind(N) == SecondFixed()) and 120 =< dock.size_p(N) and dock.size_p(N) =< 4096) or dock.size_kind(N) == SecondFit() or (dock.size_kind(N) == Permille() and limit.ui_shell_split_ratio_min =< dock.size_p(N) and dock.size_p(N) =< limit.ui_shell_split_ratio_max)) and array.all(dock.split_nodes(T), N => dock.first_child(N) \== Empty() and dock.second_child(N) \== Empty()))).
evidence := universal.
```

### INV-UI-007 — Tab groups are non-empty

- **Statement:** A tab group has at least one tab and `active < tabs.len()`. `DockNode::Empty` appears only as the entire root.
- **Verification:** property

```formal
statement := all(T, dock_tree, holds(array.all(dock.tab_groups(T), G => array.len(tabs(G)) >= 1 and active(G) < array.len(tabs(G))) and array.all(dock.non_root_nodes(T), N => N \== Empty()))).
evidence := universal.
```

### INV-UI-008 — Tree limits

- **Statement:** The depth of the root is at most `DOCK_MAX_DEPTH` and the node count (root, floating windows and groups) is at most `ShellLimits::DOCK_MAX_NODES`.
- **Verification:** property

```formal
statement := all(T, dock_tree, holds(dock.depth(T) =< 24 and dock.node_count(T) =< limit.ui_shell_dock_nodes_max)).
evidence := universal.
```

### INV-UI-009 — Chords are unique per region and profile

- **Statement:** In one keymap profile, each chord maps to at most one command in the global scope, and at most one command in each scope region.
- **Verification:** exhaustive

```formal
statement := all(F, keymap_profile, all(C, chord, all(S, keymap_scope, holds(ui.commands_bound(F, C, S) =< 1)))).
evidence := exhaustive.
```

## 2. Requirements verified here

### REQ-UI-102 — The shell test suite covers each invariant and each registry rule

- **Statement:** Every invariant of §1 has at least one test of §3, and every menu row, palette rule and gesture has a replay or property test.
- **Priority:** must

#### AC-UI-102.1 — Invariant coverage

- **Criterion:** Each of INV-UI-001 to INV-UI-009 is named by at least one TEST of §3, with 0 invariants without a test.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008", "INV-UI-009"], I => ui.named_by_a_test_of_section_3(I))).
evidence := static("static scan of the TEST records of section 3 of testing.md for INV-UI-001 to INV-UI-009").
```

## 3. Tests

### TEST-UI-110 — Menu table matches the command registry

- **Verifies:** AC-UI-020.1, INV-UI-004
- **Method:** unit
- **Procedure:** Load the menu table and the registry. Check that every command row resolves to a registry entry with the stated payload, and that the menu count is 17.

### TEST-UI-111 — Registry resolution of predicates and commands

- **Verifies:** AC-UI-020.1, AC-UI-021.1
- **Method:** unit
- **Procedure:** Resolve every `ui:predicate.*` name used in the menu table against the predicate table of menus-predicates.md §2. Expect 0 unresolved names.

### TEST-UI-112 — Surface coverage of commands

- **Verifies:** AC-UI-024.1
- **Method:** static-analysis
- **Procedure:** For each command in the registry, check that its `Surfaces` field names at least one menu, shortcut, control, MCP tool or CLI form, with `UI: none` only where a reason is stated.

### TEST-UI-030 — Dock tree invariants under random operations

- **Verifies:** AC-UI-030.1, INV-UI-001, INV-UI-002, INV-UI-006, INV-UI-007, INV-UI-008
- **Method:** property
- **Procedure:** Run 10 000 seeded sequences of 1 to 64 operations (dock_move, resize_split, select_tab, set_collapsed, open_panel, close_panel) over trees of up to 12 panels. After every step check the invariants. For a failed operation check that the tree equals its input.

### TEST-UI-031 — Drop-target table

- **Verifies:** AC-UI-031.1
- **Method:** exhaustive
- **Procedure:** For every combination of pointer position class and layout shape in the drop table of docking.md §8.4, check the returned `DropTarget` against the table, with 0 mismatches.

### TEST-UI-033 — Palette search corpus

- **Verifies:** AC-UI-061.1, AC-UI-062.1, AC-UI-062.2
- **Method:** exhaustive
- **Procedure:** Run the fixed corpus of command-palette.md §2 (including the worked example "nl" against "New layer" = 77) and check each score and ordering against the expected values, with 0 mismatches.

### TEST-UI-036 — Gesture replay equals the committed result

- **Verifies:** AC-UI-031.2, AC-UI-032.2, AC-UI-110.3
- **Method:** replay
- **Procedure:** Replay recorded pointer sequences of drags and splitter moves. At release the committed tree equals the last preview tree, and exactly one command is recorded per gesture; a cancelled gesture records none. Replay the same for each of the six variants of `view-models.md` section 6.1 (`ColourDrag`, `CurveDrag`, `TimelineKeyMove`, `TimelineRect`, `ColumnResize`, `RowDrag`): the release dispatches the command of that table row once (none for `ColumnResize`, whose width lands in `UiTransient.column_widths`), no command is recorded before release, and a cancel records none.

### TEST-UI-040 — Layout serialization round trip

- **Verifies:** AC-UI-039.1, INV-UI-001, INV-UI-002
- **Method:** round-trip
- **Procedure:** For 500 generated trees, serialize, parse and compare. The egui_dock mapping of docking.md §12 is injective, so each tree maps back to itself.

### TEST-UI-082 — Toast expiry lag is bounded

- **Verifies:** AC-UI-080.2
- **Method:** replay
- **Procedure:** Replay a timed sequence of posts and ticks. A notification is visible in exactly the frames where `now < expires_at`, except for at most one frame after the boundary when no tick arrives, as ADR-0972 states.

### TEST-UI-102 — Preference write validation

- **Verifies:** AC-UI-101.1, AC-UI-100.2
- **Method:** property
- **Procedure:** Run the 200 generated `PreferenceChange` payloads of AC-UI-101.1, and check that invalid payloads leave `Preferences` byte-identical and return the listed error.

### TEST-UI-103 — Preference file carries the schema version

- **Verifies:** AC-UI-101.2
- **Method:** round-trip
- **Procedure:** Write 50 preference files and read each back; check `schema_version = 1` and that the parsed value equals the written one.

### TEST-UI-032 — Split allocation corpus

- **Verifies:** AC-UI-032.1, AC-UI-032.3, AC-UI-032.4
- **Method:** exhaustive
- **Procedure:** For every split of the allocation corpus and every extent from 0 to 4096 points, compute `first` and `second` by docking.md §5.2 with `SPLITTER_W` and check the sums, the minima and the boundary extents of AC-UI-032.1. For each splitter, check the hit test of AC-UI-032.3 at the 12 points around the gap. Check the clamp of AC-UI-032.4 for the dock-tree and the panel-body inputs over the same extents. 0 mismatches.

### TEST-UI-037 — Restore places a closed panel at its recorded place

- **Verifies:** AC-UI-036.1
- **Method:** property
- **Procedure:** For 1000 seeded trees, close one panel, then call `open_panel(Restore)`. Check that the panel is a tab of the group at the recorded path when that group exists, and otherwise at the nearest surviving ancestor per docking.md §4.6 step 2.

### TEST-UI-120 — Golden-image set of the shell layouts

- **Verifies:** AC-UI-043.1, AC-UI-050.1, AC-UI-063.1, AC-UI-073.1, AC-UI-081.1
- **Method:** golden-image
- **Procedure:** One image per documented layout: the <!--n:defs:ui:ws.!ui:ws.user-->fifteen presets of workspaces-presets.md §2, canvas fullscreen, the palette open with a fixed query, one modal per size class of §1.3 and the toast stack of AC-UI-081.1. Each is rendered at 1024 × 640, 1366 × 768 and 1920 × 1080 points in the native host and the browser host. The images are the fixed reference for docking, chrome and palette, and a DS token change changes them in one place (index.md §6).

### TEST-UI-121 — Exactly one focus owner while a region is visible

- **Verifies:** INV-UI-003, AC-UI-090.1
- **Method:** property
- **Procedure:** Run the 10 000 random interaction sequences of AC-UI-090.1 (presses, opens, closes, collapses, fullscreen changes). After each step check that exactly one `FocusRegion` is set and that it is visible.

### TEST-UI-122 — View models are pure functions of their inputs

- **Verifies:** INV-UI-005, AC-UI-110.1
- **Method:** property (INV-UI-005) and conformance (AC-UI-110.1)
- **Procedure:** For 10 000 generated `AppState` values and times, call every `view_*` function twice with equal inputs and check that outputs are equal; the outputs of the emitted Rust must also agree with Noema's reference machine on the same inputs (ADR-0015). Each function is checked to read only the inputs listed in view-models.md §1; a call with a changed `now` changes only the outputs that depend on `now`.

### TEST-UI-123 — Chords are unique per profile and region

- **Verifies:** INV-UI-009, AC-UI-023.1
- **Method:** exhaustive
- **Procedure:** For both profiles, enumerate every (chord, scope region) pair of the keymap file and check that each maps to at most one command. The browser profile's pairs are also checked against AC-UI-025.2.

### TEST-UI-124 — Browser keymap disjoint from the reserved list

- **Verifies:** AC-UI-025.2
- **Method:** unit
- **Procedure:** Intersect the chords bound in `KeymapProfile::Browser` with the reserved list of platforms/browser-host.md §9.1. Expect an empty set, and check each alternative of menus-predicates.md §4.2 against its command.

### TEST-UI-125 — Palette tie-break order on a fixed corpus

- **Verifies:** AC-UI-062.3
- **Method:** unit
- **Procedure:** Run the four-entry corpus of AC-UI-062.3 with the query `ab` and check the result order and the scores 200, 200, 136 and 200.

### TEST-UI-126 — Escape precedence over the six targets

- **Verifies:** AC-UI-093.1
- **Method:** unit
- **Procedure:** For each of the 64 subsets of the six Escape targets of focus-and-keyboard.md §6, present at once, send one Escape and check that only the first present target in §6 order is closed.

### TEST-UI-104 — Command registry registration of shell commands

- **Verifies:** AC-UI-100.1
- **Method:** mcp-contract
- **Procedure:** List the MCP tools and CLI subcommands and check that each `cmd:ui.*`, `cmd:workspace.*`, `cmd:panel.*` and `cmd:prefs.*` identifier has one of each.

### TEST-UI-127 — Keymap contexts and Delete by focus

- **Verifies:** AC-UI-097.1, AC-UI-097.2
- **Method:** ui-interaction
- **Procedure:** Drive the six focus and selection states of AC-UI-097.1 with the default keymap and check the one command each `Delete` issues, then run the 500 generated keymaps of AC-UI-097.2 through the resolver of focus-and-keyboard.md §4.1 against a reference evaluator.

### TEST-UI-128 — Preset trees reproduce the workspace rectangles

- **Verifies:** AC-UI-050.4, AC-UI-050.5, AC-UI-050.6
- **Method:** unit
- **Procedure:** For each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets, allocate `preset(id)` under the reference metrics of types.md §9.1a in the three work areas, compare each region with the table of `frontend/workspaces/<id>.md`, check that every panel of a tree is a registry row, then check the pixel_edit panels and the cel creation of AC-UI-050.5, and run the viewport-floor check of AC-UI-050.6 for the 15 presets at 1024 x 640, 1366 x 768 and 1920 x 1080 and for 200 generated trees at 1024 x 640.

### TEST-UI-129 — Series confirmation outcomes

- **Verifies:** AC-UI-143.1
- **Method:** ui-interaction
- **Procedure:** Pick the first file of a 3-file series and of a single file; check the modal text, the Yes path and the four No paths of dialogs-notifications-progress.md §1.5, and the command issued by each.

### TEST-UI-130 — Classic-editing menu rows

- **Verifies:** AC-UI-144.1
- **Method:** unit
- **Procedure:** Evaluate the 10 rows of menus-file-edit-view-image-layer-select.md §9 against 200 generated `MenuContext` values and both keymap profiles as AC-UI-144.1 states.

### TEST-UI-131 — Wind form builds the SCN-02 wind

- **Verifies:** AC-UI-142.1, AC-UI-142.2
- **Method:** ui-interaction
- **Procedure:** Drive the controls of menus-animation-physics-scene.md §3.1 to the SCN-02 wind and check the single `cmd:scene.set_wind` envelope; then check the limit and range cases of AC-UI-142.2.

### TEST-UI-132 — Recovery panel

- **Verifies:** AC-UI-145.1
- **Method:** ui-interaction
- **Procedure:** Provide 3 entries through `qry:autosave.recoverable`, press Recover, Discard with and without the confirmation, and Refresh, and check the commands issued and the start-up notification.

### TEST-UI-133 — Reference metrics reproduce the work areas

- **Verifies:** AC-UI-013.1, AC-UI-015.1
- **Method:** golden-image
- **Procedure:** Render the chrome with the reference metrics of types.md §9.1a at 1920 x 1080, 1366 x 768 and 1024 x 640 and check the menu bar, context bar and status bar heights and the work areas 1872 x 1000, 1318 x 688 and 976 x 560.

### TEST-UI-134 — File menu reaches project import and export

- **Verifies:** AC-UI-018.1
- **Method:** ui-interaction
- **Procedure:** For each of the 2 profiles (native, browser) and both capability states of the browser save picker, open the File menu with `F10` and with a pointer press, move to `ui:menu.file.import_project` and to `ui:menu.file.export_project`, activate each with `Enter`, and check that each issues one parameter form for `cmd:project.import` and `cmd:project.export` respectively, and that the browser save choice lists the targets of section 8 of `menus-file-edit-view-image-layer-select.md` in the stated order.

### TEST-UI-135 — Terrain panel controls and sculpt stroke

- **Verifies:** AC-UI-146.1
- **Method:** ui-interaction
- **Procedure:** On a 64 x 64 authored terrain, drive 20 generated sculpt strokes of 3 to 400 pointer samples and compare each issued `cmd:terrain.set_heights` with a reference evaluation of the brush rules of `panel-registry.md` section 1.6; press Escape during a stroke; switch the source to `Generated` and check the disabled toggle; edit one field of each of the elevation, cliffs, layers and water-level controls and check the single `cmd:terrain.update`; press Delete with and without the confirmation.

### TEST-UI-136 — Host start probe

- **Verifies:** AC-UI-147.1
- **Method:** ui-interaction
- **Procedure:** Start the host with 0, 1, 64 and 70 generated recent entries and a recoverable list that is empty or not; check the one `cmd:autosave.probe` issued before the first interactive frame, its location count and order, the single `Warning` notification, and the second `cmd:autosave.probe` of Refresh.

### TEST-UI-137 — Quit and close carry no force flag

- **Verifies:** AC-UI-010.2
- **Method:** ui-interaction
- **Procedure:** With 2 dirty documents send a close request and choose Cancel, Save all and Discard in 3 runs; check that every `cmd:app.quit` envelope has the empty payload, that Discard issues `cmd:project.close { confirmed: true }` for each dirty project before the quit and none without the confirmation, and that no envelope of any run has a `force` field.

### TEST-UI-138 — The UI queries are answered by one implementation

- **Verifies:** AC-UI-111.1, AC-UI-111.3
- **Method:** property
- **Procedure:** For 2000 generated `AppState` values, queries and times, call `query` for `qry:ui.palette_search`, `qry:ui.menu_state` and `qry:ui.menu_context` and call `view_palette`, `view_menus` and `derive_menu_context` on the same inputs, and compare the values. Check the dependency table of the crate graph for an edge from `eidovra-view` to `eidovra-core` and for no edge from `eidovra-core` to `eidovra-view`.

## 4. Coverage summary

Invariants: 9 (INV-UI-001 to INV-UI-009). Tests defined in §3: 33 (TEST-UI-110, -111, -112, -030, -031, -032, -033, -036, -037, -040, -082, -102,
-103, -104, -120, -121, -122, -123, -124, -125, -126, -127, -128, -129, -130, -131, -132, -133, -134, -135, -136, -137, -138). Every invariant of §1 has at least one test: INV-UI-001, -002, -006, -007, -008 by TEST-UI-030;
INV-UI-003 by TEST-UI-121; INV-UI-004 by TEST-UI-110; INV-UI-005 by TEST-UI-122; INV-UI-009 by TEST-UI-123. The tests of the other acceptance criteria are TEST-UI-139 to TEST-UI-168 in [testing-coverage.md](testing-coverage.md). Every `TEST-UI` identifier referenced by
the shell documents (docking.md, menus-predicates.md, ADR-0956, ADR-0971, ADR-0972) is defined in §3.

### TEST-UI-170 — Merge Down row and predicate

- **Verifies:** AC-UI-149.1
- **Method:** unit
- **Procedure:** Generate 300 sprites with nested layers of the four kinds and random lock and visibility flags, make each layer active in turn, compute `layer_mergeable_down` through `view_menus`, and compare it with the success or refusal of `cmd:layer.merge_down` run on a copy of the document (it must succeed exactly when the row is enabled). Activate each enabled row and check the one envelope and its payload, check that neither keymap profile binds a chord to the row, and check the position of the row in `ui:context.layer`. Against a build that drops the visibility test of the target the comparison fails on the sprites whose lower sibling is hidden.
