# Asset history and compare

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1468 to REQ-UI-1469. Window arrangement: `workspaces/asset-management.md`.

## ui:panel.scene_revision_compare — Asset history and compare

The visual history of one asset: its revisions with thumbnails, a side-by-side or difference comparison of any two, and restore. It complements the document-wide `ui:panel.revision_history` with the per-asset view of `persistence/asset-history.md`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Asset history: oak_tree ---------------------------------- [side|diff|onion] [restore] 24
| r0412 now      Edit (3 nodes)        [thumb 48]   <- compared as B                       | 56
| r0410 10:33    Renamed               [thumb 48]                                          | 56
| r0407 09:50    Edit (1 node)         [thumb 48]   <- compared as A                       | 56
| r0401 09:12    Created               [thumb 48]                                          | 56
+------------------------------------------------------------------------------------------+
| A: r0407            | B: r0412             | Diff: 1,204 px differ  nodes: Leaves, Trunk   |
| [      image A     ] | [      image B      ] | [  difference image   ]                      |
+------------------------------------------------------------------------------------------+
```

- History rows are 56 px (thumbnail 48 × 48 at (4, 4), text lines at 20 px); the compare area is a three-pane strip (side by side: A and B; diff: difference image and counts; onion: B over A at 50 %), each pane scales to fit with nearest sampling and integer zoom where possible.
- Rows come from `qry:revision.asset_history` newest first; "Load more history" appears when `history_complete` is false.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.asset_management` (`workspaces/asset-management.md` §2): the group "Right bottom" with the tabs `scene_revision_compare` and `revision_history`. The panel body is the group rectangle below its 24 px tab strip, and the panel header (24 px) sits inside it.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 1580, 561, 340, 495 | Body 471 px high. Header 24 leaves 447: history list of 4 rows of 56 px (224 px) above a compare strip of 223 px with 3 panes. |
| 1366×768 | 1026, 561, 340, 183 | Body 159 px high. Header 24 leaves 135: the list shows 2 rows of 56 px and scrolls. The compare strip is hidden (23 px is too small for it); Compare opens its panes in the floating window 480 × 360. |
| 1024×640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: header 24 leaves 536, 9 rows of 56 px. Compare opens a floating window 480 × 360 over the viewport. |

### Data source

- `qry:revision.asset_history` (paged) for the rows.
- `cmd:revision.asset_compare` result event for the images and counts (a job; progress shown).
- `qry:revision.diff` for the structural list of changed nodes.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Row click, Ctrl-click | Choose A and B for the comparison (panel-local) | none |
| Compare button, mode switch | Render and compare the chosen revisions | `cmd:revision.asset_compare` |
| Restore this version | Restore the asset to the selected revision (mode drop-down: in place, as new, undelete) | `cmd:revision.asset_restore` |
| Load more history | Load older revisions of the branch | `cmd:branch.load_history` |
| Threshold field | Per-channel difference threshold of the comparison | `cmd:revision.asset_compare` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The panel follows the first selected `SelectionTarget::Asset`. Row selection (A and B) is panel-local and does not change document selection.

Virtualization: an asset's history can exceed 200 revisions. The history list renders only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the fixed 56 px row height. The list is limited to 65 536 rows (`common.md` §9.3); the rows are paged by `qry:revision.asset_history`, and a page beyond the limit shows "Showing the first N. Refine the search." in the panel error region.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no asset selected | "Select an asset to see its history." |
| Empty: history not loaded | "History is not loaded for this branch. Load more history." (the action is the Load more history button) |
| Loading | "Loading..." in the list area, shown after 150 ms (`common.md` §2) |
| Comparing | Progress bar "Comparing..." with Cancel (`eff:CancelJob`) after 150 ms |
| Partial | "History is partial: N older revisions are not loaded. Load more history." while `history_complete` is false |
| Stale | "Out of date: the comparison was made before the asset changed. Compare again." for a comparison result whose epoch is older than the current one |
| Only in one revision | "The asset does not exist in revision A. Showing B only." |
| Restore blocked | `revision.restore_blocked — N holders block this restore` with the holder list; the asset is unchanged |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Compare | "Choose two revisions: A and B." |
| Compare with current, Restore as new asset, Copy revision id | "Select a revision first." |
| Restore in place | "The asset is deleted at the head. Use Undelete or Restore as new asset." |
| Undelete | "The asset exists at the head." |
| Load more history | "The history is complete." |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Compare with current | `cmd:revision.asset_compare` | a row is selected |
| Restore in place | `cmd:revision.asset_restore` | a row is selected and the asset exists at the head |
| Restore as new asset | `cmd:revision.asset_restore` | a row is selected |
| Undelete | `cmd:revision.asset_restore` | the asset is deleted at the head |
| Copy revision id | none (local) | a row is selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Up and Down move the focused row, Enter sets B, Shift+Enter sets A, Ctrl+Enter compares, R opens the restore confirmation, 1, 2, 3 choose the compare mode.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.scene_revision_compare` (ADR-1515). Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context. The workspace context `Workspace:ui:ws.asset_management` binds none of them. None of them is a browser-reserved chord (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N), so the browser profile binds the same chords. The digits 1, 2 and 3 act only while a row or the compare strip has focus.

### Accessibility

The list is a `listbox`; rows are named "revision r0410, 10:33, Renamed". The compare panes are `img` with the alternative text of the counts: "1,204 pixels differ, nodes Leaves and Trunk changed". Progress is a polite live region.

- Selection: setting A or B announces once "A is r0407" or "B is r0412"; moving focus between rows announces nothing.
- Results: the finished comparison announces its counts once in the polite live region; a restore refusal is announced assertively.
- Non-colour cues: the A and B markers are the text "A" and "B" on the row, not a colour; the diff pane's changed pixels are counted in text as well as drawn; the restore mode is named in its text.
- Reduced motion: the progress bar and the onion blend are shown without easing; the onion mode is a static 50 % blend.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1468 — History, compare and restore commands
- **Statement:** The panel lists revisions from `qry:revision.asset_history`, compares only through `cmd:revision.asset_compare`, restores only through `cmd:revision.asset_restore` after a confirmation naming the mode, and shows refusals without changing the asset.
- **Priority:** must

#### AC-UI-1468.1 — Restore confirmation
- **Criterion:** Restore opens a confirmation that names the revision and the mode and sends one `revision.asset_restore` envelope on Confirm and none on Cancel.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_with_history(5)].
do := [press(restore()), cancel(), press(restore()), confirm()].
expect := [confirmations == 2, envelope_kinds == ["revision.asset_restore"], mode_named == true].
```

#### AC-UI-1468.2 — Blocked restore
- **Criterion:** `err:revision.restore_blocked` shows the blocking holders and the asset's stored value is equal to before.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [old_revision_without_node_used_by_clip()].
do := [confirm_restore_in_place()].
expect := [error_line_code == "revision.restore_blocked", blockers_listed == true, asset_unchanged == true].
```

#### AC-UI-1468.3 — Compare is a job
- **Criterion:** Pressing Compare sends one `revision.asset_compare` envelope, shows progress, and displays the counts and images of the completed result; Cancel before completion shows no result.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_with_history(5), rows_chosen(2, 4)].
do := [press(compare()), complete_job()].
expect := [envelope_kinds == ["revision.asset_compare"], progress_shown == true, counts_shown == true].
```

### REQ-UI-1469 — Asset history layout
- **Statement:** The history rows and compare area match the wireframe and the counts equal the comparison result.
- **Priority:** must

#### AC-UI-1469.1 — Layout golden
- **Criterion:** The panel with 4 revisions and a completed compare matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_revision_compare"), asset_with_history(4), compare_done(), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1469.1")).
tolerance := exact.
```

#### AC-UI-1469.2 — Counts displayed
- **Criterion:** The displayed differing pixel count and node list equal `differing_pixels` and `structural` of the comparison body.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [compare_done()].
do := [open_panel()].
expect := [displayed_pixels == body_differing_pixels, displayed_nodes == body_structural_nodes].
```

### REQ-UI-1243 — Asset history states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.scene_revision_compare`.
- **Priority:** must

#### AC-UI-1243.1 — States, sizes and context
- **Criterion:** The states empty-no-asset, loading, comparing, partial, stale and only-in-one-revision render the exact texts of the States table (string equality, 6 of 6); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 1580,561,340,495, 1026,561,340,183 and rail 1000,56,24,560 with overlay 200 wide and 560 high, at tolerance 0, with 4, 2 and 9 history rows of 56 px; the chords Up, Down, Enter, Shift+Enter, Ctrl+Enter, R, 1, 2 and 3 are bound in `Panel:ui:panel.scene_revision_compare` and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_revision_compare"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_asset", "loading", "comparing", "partial", "stale", "only_in_one"]), read_group_rects(), read_list_rows(), read_keymap_context(["Up", "Down", "Enter", "Shift+Enter", "Ctrl+Enter", "R", "1", "2", "3"])].
expect := [state_texts == table_texts, group_rects == [[1580, 561, 340, 495], [1026, 561, 340, 183], [1000, 56, 24, 560]], list_rows == [4, 2, 9], keymap_context == "Panel:ui:panel.scene_revision_compare", reserved_chords_bound == 0].
```

### TEST-UI-1243 — Asset history states, sizes and keymap context
- **Verifies:** AC-UI-1243.1
- **Method:** ui-interaction

### TEST-UI-1468 — History, compare and restore commands
- **Verifies:** AC-UI-1468.1, AC-UI-1468.2, AC-UI-1468.3
- **Method:** ui-interaction

### TEST-UI-1469 — Asset history layout
- **Verifies:** AC-UI-1469.1, AC-UI-1469.2
- **Method:** ui-interaction
