# Window and chrome

Owner: UI. Requirements `REQ-UI-010` to `REQ-UI-016`, `REQ-UI-140`. Decisions: ADR-0984 (window
decorations and menu placement), ADR-0901 (docking), ADR-0903 (browser keys).

The chrome is the set of fixed regions around the dock area: menu bar, context bar, tool strip, status bar, and the
window title. Every region is drawn by the boundary from a view model (view-models.md §2) and has no state of its own
beyond `UiTransient`.

## 1. Layout of the workspace

From top to bottom and left to right, the workspace is a grid of fixed and flexible regions:

```
+----------------------------------------------------------------------------+
| MENU BAR (24 pt)                                                            |
+----------------------------------------------------------------------------+
| CONTEXT BAR (32 pt, shown when the active tool or selection has options)    |
+------+-----------------------------------------------------------------------+
| TOOL | DOCK ROOT (DockTree; flexible)                                        |
| STRIP|                                                                       |
| 40pt |                                                                       |
+------+-----------------------------------------------------------------------+
| STATUS BAR (24 pt)                                                          |
+----------------------------------------------------------------------------+
```

- The tool strip is hidden when `Preferences::show_tool_strip` is false; the status bar when `show_status_bar` is false.
- The context bar is 0 points high when it has no content; it never shows an empty bar.
- Fullscreen `Canvas` hides the menu bar, every dock panel except the viewport region, and the status bar; it keeps the tool strip
  and the context bar (documents-and-fullscreen.md §4).
- The dock root occupies the remaining area: `window_w × (window_h − ShellMetrics::menu_bar_h − context_bar_h − status_bar_h)` minus the tool strip width.

**The regions as definitions (WG-6729).** At the reference metric set (`types-constants.md` section 9.1a) the menu bar is the rectangle `(0, 0, W, 24)`, the tool-options bar `(0, 24, W, 32)`, the tool strip
`(0, 56, 48, H - 80)`, the status bar `(0, H - 24, W, 24)` and the dock root the work area `(48, 56, W - 48, H - 80)`. The four bars are *bands* and the groups of the dock root are *frames* of the spacing system
(`design-system/tokens.md` section 4.1, ADR-1647, WG-6997): bands meet edge to edge along their own edge lines; no frame touches a band or the window's edge, the
gutter `ds.gutter` (4) lies between them (`docking-layout.md` section 5.5 step 5), and two frames face each other across `SPLITTER_W`; the content of every band
starts and ends on the window's content line `ds.content_inset` (8); a band's separators and edges are derived from its own rectangle, so nothing it draws reaches a
neighbour. The title of the window with no sprite is `Eidovra`, with an active sprite `<sprite name> - Eidovra` (section 2.1; `view.title`; ADR-1646 keeps the operating-system title bar and draws the document indicator in the info row of the menu bar row, `view-models.md`).

```noema view.title
def view.title :: app_state -> str.
view.title(State) :=
    case(view.active_sprite(State), [ None() => "Eidovra", Some(S) => str.concat(case(name(S), [ SpriteName(N) => N ]), " - Eidovra") ]).
```

## 2. Native window

### 2.1 Window identity

- Title string: `Eidovra — <project name>`; when the active project is dirty, `Eidovra — <project name> •`. With no project,
  `Eidovra`. The project name is the PER project name; a project with no name shows `Untitled`.
- The title changes only when the state changes, not every frame (the host compares the last title it set).
- The window is created with the operating-system title bar and window controls (ADR-0984). The application draws no decorations.
- Minimum inner size: `MIN_WORKSPACE_W × MIN_WORKSPACE_H`, which equal the DS tokens `window_min_w` × `window_min_h` (1024 × 640 points; types.md section 9.2, ADR-0022), set by the host before the first frame.
- The frame is laid out for the size the host gives `app.view` as input (`view-models.md` section 1, owner decision of 2026-12-11); the initial size is 1440 × 900 points, or the last size saved in `Preferences` (not saved in version 1: always 1440 × 900 for the first
  window of a session).

### 2.2 Close request

The operating-system close button and `Mod+Q` (native keymap) both submit `cmd:app.quit` with the empty payload `{}` (ARCH; `cmd:app.quit` has no `force` field, ADR-0869, REQ-PER-056, ADR-0146 item 17).

- If `err:app.unsaved_changes` (ARCH, details `documents`) is returned, the shell opens a `Confirm` modal (dialogs-notifications-progress.md §1.4) listing the dirty
  documents in `detail_items`; `Save all` issues `cmd:project.save` for the project and then `cmd:app.quit`; `Discard` is the confirmed
  discard path of ADR-0869 and REQ-PER-056: behind this confirmation dialog the shell issues `cmd:project.close { project, discard_scratch: false, confirmed: true }`
  for each open project with a dirty document (as the Human-trust actor of PER), and then `cmd:app.quit`, which no longer finds a dirty
  document. No close path of the shell carries a `force` field or any quit payload, and `Discard` is the confirmed path above and nothing else; `Cancel` leaves the window
  open and issues no command.
- A second close request while that modal is open is ignored.

### 2.3 Host start sequence

The host (native or browser) runs these steps once, in this order, before the first interactive frame is accepted; each step that issues a command issues it as the Host-trust actor with one envelope:

1. Load `Preferences` and the layouts (REQ-UI-054); an unparseable file, or one whose tree violates INV-UI-001 to INV-UI-008, is renamed to `preferences.corrupt-<unix-ms>.json`, the defaults of workspaces-presets.md §5.3 step 2 are used and an `Error` notification names the renamed file (workspaces-presets.md §5.3 step 4, DEF-UI-R11-545); there is no per-workspace fallback.
2. Convert the `locator` of each `type:RecentEntry` of `Preferences.recent` to a `StoreLocation` (PLAT; by the three locator forms of types.md §4 `RecentEntry`: `native:<key>` and `opfs:<name>` convert, a `handle:<token>` entry and any other entry are skipped), keep the first `RECOVERY_PROBE_MAX` (64) in the order of `Preferences.recent`, and issue `cmd:autosave.probe { locations }` (PER, REQ-PXL-803). With no recent entries the command is issued with an empty list and the recovery list stays empty.
3. When the receipt reports at least one entry, `qry:autosave.recoverable` is not empty and the shell posts the one `Warning` notification of panel-registry.md §1.3 whose action opens `ui:panel.recovery`. The Recover Files list of the Home view is that panel: its list, Recover button and double-click action are `ui:control.recovery.list` and `ui:control.recovery.recover` (the double-click on a row is a gesture of that control), and its Refresh button `ui:control.recovery.refresh` issues `cmd:autosave.probe` again (panel-registry.md §1.3).
4. Activate the saved workspace and draw the first frame.

#### REQ-UI-147 — Start-up probes for recoverable projects

- **Statement:** The host start sequence issues exactly one `cmd:autosave.probe` before the first interactive frame, and the Recover Files list is `ui:panel.recovery`.
- **Priority:** must

##### AC-UI-147.1 — One probe, one notification

- **Criterion:** For starts with 0, 1 and 64 generated recent entries, and with 70 entries of which only the first 64 are probed, each start issues exactly 1 `cmd:autosave.probe` with at most 64 locations in the order of `Preferences.recent` before the first interactive frame, posts exactly 1 `Warning` notification when `qry:autosave.recoverable` is not empty and none when it is empty, and Refresh issues exactly 1 further `cmd:autosave.probe`, with 0 differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [starts(recent_entries(0), recent_entries(1), recent_entries(64), recent_entries(70)), repeated_runs(20)].
do := [start_host_each_start(), refresh_panel()].
expect := [autosave_probe_commands_per_start == 1, probe_before_first_interactive_frame == true, probe_locations_max == 64, probe_locations_in_recent_order == true, probed_locations_of_70_entries == first(64), warning_notifications_when_recoverable_nonempty == 1, warning_notifications_when_recoverable_empty == 0, refresh_probe_commands == 1, differences == 0].
```

## 3. Browser workspace

- The canvas element fills the page's viewport and is the only element of the page besides the bootstrap page (ADR-0002). The page has no
  browser chrome of its own; it is the workspace.
- `document.title` uses the same string as the native title (§2.1). PLAT updates it from the title the host computed.
- Before unload, when the project is dirty, the page registers a `beforeunload` confirmation; the browser shows its own generic prompt (the
  message text is not controllable in modern browsers). The prompt is shown only when `project_dirty` is true.
- The browser workspace uses `KeymapProfile::Browser` (menus-predicates.md §4).
- Screen-reader support in the browser is `Degraded` (ADR-0979, rulings-r1 R7.11) until PLAT pins an egui/eframe version with a verified
  AccessKit web adapter; PLAT records the capability row. The shell does not hide its chrome from assistive technology on that account.
- Fullscreen: the View menu item calls the Fullscreen API from the user gesture (documents-and-fullscreen.md §4.3).
- The browser has no separate window: `FullscreenMode::Window` and `Off` differ only in the browser's own fullscreen state.

## 4. Title bar decision

There is one chrome model in version 1 (ADR-0984). Native windows keep the operating system's title bar and window controls; the browser has
no chrome of its own. On both hosts the menu bar is an egui surface and the first row of the workspace, and it is the only menu surface. No
platform global menu is used, and no alternative chrome (custom decorations or a second menu surface) is specified.

## 5. Menu bar

- Height `ShellMetrics::menu_bar_h` (24 Compact, 26 Standard; types.md section 9.1). Items are the top-level menus in this order: File, Edit, View, Image, Layer, Select, Sprite, Generate, Geometry,
  Rig, Animation, Physics, Scene, Tools, Window, Settings, Help.
- Each top-level title is a box of its label plus `Controls.pad_x` (8) on each side, the boxes edge to edge from the window's left edge, so two labels are 16 points apart; hover and open fill the whole box (`design-system/chrome.md` section 4.1, WG-6997; the earlier 8 points between labels ran them together). Font size and weight from DS. A menu opens on press or on
  `F10` (keyboard). Hover over another top-level label while a menu is open switches the open menu.
- A menu's rows are the rows of its `ui:menu.<menu>.*` table (menus-*.md). Submenus open on hover after 150 ms or on `ArrowRight`.
- Rows show: label, shortcut (or browser alternative marked `(browser)` when the profile is Browser), and a checkmark column when the row
  is a toggle. A disabled row is drawn with the disabled token and cannot be activated; its tooltip gives `disabled_reason`.
- Keyboard: `ArrowUp`/`ArrowDown` move between rows, skipping separators and disabled rows; `ArrowLeft`/`ArrowRight` move between top-level
  menus; `Enter` activates; `Escape` closes one level. Menus, rows and alert-dialog buttons have mnemonic letters, as in classic editing
  (`editor/pixel/classic-gaps/menu-mnemonics.md`, ADR-1249): underlined while the bar is active, plain letters inside an open menu, `Alt+letter` on the native profiles when the keymap does not bind it, and only after `F10` on the browser profile.

## 6. Context bar

- Height `ShellMetrics::context_bar_h` (28 Compact, 32 Standard) when visible. Content is the option row of the active tool (PXL `ToolSettings`) followed by the controls of the
  current selection kind, in the order of view-models.md §5.3.
- A control's identifier is `ui:toolbar.context.<control>`; the list of controls is in panel-registry.md §4.
- The context bar is always derived from `MenuContext` and the tool settings, never from egui memory.

## 7. Tool strip

- Width `TOOL_STRIP_W = 48`; buttons 32 x 32 points on the band content line (`x = 8`) with 8 points between buttons, so one 40-point tool cell per tool (ADR-1650; the buttons were 24 x 24 at a 32-point pitch in a 40-point strip); each draws its 20 x 20 icon (`design-system/icons.md` section 7.5); when the 24 buttons do not fit the strip's height they shrink in height only (`ws.pixel_edit.tool_h`); one button per tool of `qry:tool.list` (PXL), in the
  order the tool list returns. Activating a button issues `cmd:tool.select`.
- Tool keys are the ADR-0497 keys owned by PXL; the button tooltip shows the chord.
- The strip scrolls vertically when the tool list is longer than the height; it never wraps.

## 8. Status bar

- Height `ShellMetrics::status_bar_h` (22 Compact, 24 Standard). Three groups: left, centre, right. Segment contents are in panel-registry.md §3 and `StatusBarModel` (types.md §7).
- A segment with an `activation` command issues that command on click; segments without one are not interactive.
- Progress segments show a 96 × 6 point bar. Indeterminate progress animates at 1 cycle per 1.2 s (motion-reduction, `accessibility/`
  decides the reduced form; the shell shows a static bar when the reduced-motion preference is set).

## 9. Context menus

- Opened by secondary press (right button, or the pen barrel button) on a region that has a context menu, and by the `ContextMenu` key or
  `Shift+F10` when the focused region has one.
- The menu is anchored at the pointer (or at the focused element's top-left for the keyboard). It is clamped inside the workspace.
- Its rows are references to existing `ui:menu.*` rows, in the order of the `ui:context.*` table (panel-registry.md §5). No context-only command exists.
- A context menu closes on activation, `Escape`, a click outside, or a window change of focus region.

## 10. Requirements

### REQ-UI-010 — Native window identity and close

- **Statement:** The native window shows the title of §2.1, starts at 1440 × 900 points, enforces the workspace minimum, and turns every close request into `cmd:app.quit` with the empty payload.
- **Priority:** must

#### AC-UI-010.1 — Title string

- **Criterion:** For a project named `Forest` that is clean, the title is `Eidovra — Forest`; after one edit it is `Eidovra — Forest •`; with no project it is `Eidovra`; for an unnamed project it is `Eidovra — Untitled`, for all four states, with 0 differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.title_of(named_project("Forest", false)) == "Eidovra — Forest" and ui.title_of(named_project("Forest", true)) == "Eidovra — Forest •" and ui.title_of(no_project()) == "Eidovra" and ui.title_of(unnamed_project(false)) == "Eidovra — Untitled").
evidence := concrete.
```

#### AC-UI-010.2 — Close with unsaved changes

- **Criterion:** A close request on a window with 2 dirty documents opens the confirmation modal listing both names, and closing with `Cancel` leaves the window and project unchanged; a second close request while the modal is open issues no command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window_with_dirty_documents(2)].
do := [close_request(), cancel(confirmation_modal), close_request_while_modal_open()].
expect := [confirmation_modal_opened == true, modal_lists_both_document_names == true, window_open_after_cancel == true, project_unchanged_after_cancel == true, commands_for_second_close_request == 0].
```

### REQ-UI-011 — Browser workspace equivalence

- **Statement:** The browser workspace presents the same chrome, menus, palette, dialogs and layouts as native, with the browser-specific differences listed in §3 and in REQ-UI-140.
- **Priority:** must

#### AC-UI-011.1 — Same widget tree

- **Criterion:** For the same `AppState` and window size, the native and browser builds produce the same ordered list of chrome regions with identical rectangles in points, for 8 window sizes from 1024 × 640 to 2560 × 1440, with 0 differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [same_app_state(), window_sizes(8, from(1024, 640), to(2560, 1440))].
do := [render_native(), render_browser()].
golden := native_chrome_regions().
tolerance := exact.
expect := [chrome_region_order_equal == true, chrome_rectangles_identical_in_points == true, differences == 0].
```

#### AC-UI-011.2 — Unload prompt only when dirty

- **Criterion:** The page registers the unload confirmation exactly when `project_dirty` is true, in 100 % of 200 state sequences tested in the browser harness.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_harness(), state_sequences(200)].
do := [replay_state_sequences_in_browser()].
expect := [unload_confirmation_registered == project_dirty, share_of_sequences_passing == 100].
```

#### AC-UI-011.3 — Browser below the workspace minimum

- **Criterion:** With the page viewport at 900 × 600 CSS pixels, the page scrolls on both axes, the canvas is exactly 1024 × 640 CSS pixels, the chrome rectangles equal those at 1024 × 640 (AC-UI-011.1), and a click on any panel control reaches its handler, with no message in place of the layout and no locked panel (ADR-0999, docking.md §5.4), in 100 % of the 6 sizes tested.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_page(viewport_css(900, 600)), sizes_tested(6)].
do := [resize_page_viewport(), click_each_panel_control()].
expect := [page_scrolls_horizontal == true, page_scrolls_vertical == true, canvas_css_width == 1024, canvas_css_height == 640, chrome_rectangles_equal_1024_x_640 == true, panel_control_click_reaches_handler == true, message_in_place_of_layout == false, locked_panels == 0, share_of_sizes_passing == 100].
```

### REQ-UI-012 — Title bar is operating-system or absent

- **Statement:** Native windows use operating-system decorations and the application draws no title bar; the browser has none; the menu bar is the first row of the workspace on both hosts.
- **Priority:** must

#### AC-UI-012.1 — No application-drawn decorations

- **Criterion:** The native host builds its window with `decorations = true`, and the chrome region list of the shell has 0 regions above the menu bar, checked by a unit test over 8 window sizes.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? "checked by a unit test over 8 window sizes" does not name the 8 sizes (the criterion gives only the count), and the statement needs them as the domain of a quantifier. Which 8 window sizes are meant, or is the claim that the chrome has no region above the menu bar for every window size?

### REQ-UI-013 — Menu bar placement and navigation

- **Statement:** The menu bar has the 18 top-level menus in the stated order, is `REF_MENU_BAR_H` (24) points high under the reference metrics (types.md §9.1a), and is fully keyboard-operable as §5 states.
- **Priority:** must

#### AC-UI-013.1 — Order and height

- **Criterion:** The top-level menu list equals `[File, Edit, View, Image, Layer, Select, Sprite, Generate, Geometry, 3D, Rig, Animation, Physics, Scene, Tools, Window, Settings, Help]` and the bar height is 24 points under the reference metrics (`ShellMetrics::menu_bar_h` of the Compact density), at 3 font scales of 100, 125 and 150 percent.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [font_scales([1.00, 1.25, 1.50]), density_compact()].
do := [render_menu_bar()].
golden := top_level_menu_list_and_bar_height(24).
tolerance := exact.
expect := [top_level_menus == ["File", "Edit", "View", "Image", "Layer", "Select", "Sprite", "Generate", "Geometry", "3D", "Rig", "Animation", "Physics", "Scene", "Tools", "Window", "Settings", "Help"], menu_bar_height == 24].
```

#### AC-UI-013.2 — Keyboard operation

- **Criterion:** In a scripted run from the workspace, `F10`, `ArrowRight` (to Edit), `ArrowDown` (to the second enabled row) and `Enter` open the submenu of that row; a further `Escape` closes one level per press, and no command is issued by the scripted run. The run is repeated for each of the 18 top-level menus with 0 failures.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace(), top_level_menus(17)].
do := [for_each_top_level_menu(key("F10"), key("ArrowRight"), key("ArrowDown", to_second_enabled_row()), key("Enter"), key("Escape"))].
expect := [submenu_opened_for_second_enabled_row == true, escape_closes_one_level_per_press == true, commands_issued_by_run == 0, menus_tested == 17, failures == 0].
```

### REQ-UI-014 — Context toolbar appears only with content

- **Statement:** The context bar is `REF_CONTEXT_BAR_H` (32) points high under the reference metrics when its content list is non-empty and 0 points otherwise.
- **Priority:** should

#### AC-UI-014.1 — Height follows content

- **Criterion:** For 40 generated states, the context bar height is 32 when the control list is non-empty and 0 when it is empty, with 0 exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, holds(ui.context_bar_height(S) == (ui.control_list_nonempty(S) -> 32 ; 0))).
evidence := sampled(gen.AppState, 40).
```

### REQ-UI-015 — Status bar placement and content sources

- **Statement:** The status bar is `REF_STATUS_BAR_H` (24) points high at the bottom under the reference metrics, with three groups of segments whose contents come only from `StatusBarModel`.
- **Priority:** must

#### AC-UI-015.1 — Height and source

- **Criterion:** The status bar height is 24 points under the reference metrics (`ShellMetrics::status_bar_h` of the Standard density) for 3 window sizes, and every segment text equals the text of `qry:ui.status_bar` for the same state, with 0 differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [window_sizes(3), density_standard(), state_of_qry_ui_status_bar()].
do := [render_status_bar()].
golden := status_bar_reference(24).
tolerance := exact.
expect := [status_bar_height == 24, every_segment_text_equals_qry_ui_status_bar == true, differences == 0].
```

### REQ-UI-016 — Context menus

- **Statement:** A secondary press or `Shift+F10` opens the context menu of the focused region, whose rows are references to existing menu rows, and the menu closes as §9 states.
- **Priority:** must

#### AC-UI-016.1 — Rows reference menu rows

- **Criterion:** For every `ui:context.*` table, every row's identifier is a `ui:menu.*` row, with 0 exceptions, checked by the registry test.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, context_table, all(R, context_row, holds(ui.row_of_context_table(R, C)) => holds(ui.row_id_is_menu_row(R)))).
evidence := exhaustive.
```

#### AC-UI-016.2 — Clamped placement

- **Criterion:** A context menu opened at each of the 4 workspace corners is fully inside the workspace for every window size from 1024 × 640 to 2560 × 1440, with 0 exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace_corners(4), window_sizes_from(1024, 640, to(2560, 1440))].
do := [open_context_menu_at_each_corner()].
expect := [menu_fully_inside_workspace == true, exceptions == 0].
```

### REQ-UI-140 — Native and browser differences are enumerated

- **Statement:** Every difference between the native and browser workspaces is listed in this file or in `menus-predicates.md`, and no other difference exists.
- **Priority:** must

#### AC-UI-140.1 — Differences list is complete

- **Criterion:** A test enumerates all menu rows, shell commands and chrome regions and compares native and browser outputs; every difference found is in the enumerated list, with 0 unlisted differences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [menu_rows(all), shell_commands(all), chrome_regions(all), enumerated_differences(window_and_chrome_section_3, menus_predicates)].
reference := native_output().
expect := [every_difference_found_is_enumerated == true, unlisted_differences == 0].
```
