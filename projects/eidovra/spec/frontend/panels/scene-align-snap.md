# Snap, align and distribute

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1458 to REQ-UI-1459 and REQ-UI-1225. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_align_snap — Snap, align and distribute

Snap settings of the scene (grid, objects, tile cells, angle, guides) and the align and distribute actions for the selected objects. The viewport uses the same settings through `qry:scene.snap`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Snap and align ----------------------------------------------------------------+ 24
| Snap  [x] Grid  [x] Objects  [ ] Tile cells  [x] Guides      Angle [15] deg       | 24
| Grid size [16] [16]   Offset [0] [0]   Tolerance [6] px                            | 24
+-----------------------------------------------------------------------------------+
| Align:  [L] [CH] [R] [T] [CV] [B]      To: (o) Selection  ( ) Key object  ( ) Scene| 24
| Distribute: [H gaps] [V gaps] [H centres] [V centres]                             | 24
+-----------------------------------------------------------------------------------+
```

- 24 px property rows. The align and distribute buttons are 22 × 22 px with 4 px gaps and tooltips naming the operation and its shortcut.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group right bottom (reached through the group's tab overflow list). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 481, 340, 575 | Full layout; body 551 px. |
| 1366x768 | 1026, 481, 340, 263 | Full layout; body 239 px. |
| 1024x640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: each row wraps into two rows; the buttons keep 22 px hit squares. |

### Data source

- `qry:scene.snap` for the settings and the guides.
- `qry:selection.get` for the objects to align.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Snap toggles, grid size, offset, tolerance, angle | Change the scene's stored snap settings | `cmd:scene.snap_set` |
| Align buttons | Align the selection to the chosen reference | `cmd:scene.object_align` |
| Distribute buttons | Distribute the selection with equal gaps or centres | `cmd:scene.object_distribute` |
| Hold-Alt override in the viewport | `local:alt_override`: temporarily disable snapping (session state) | none (no command) |

A `local:` action in the table above is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

Align and distribute act on the selected `SelectionTarget::SceneObject` items. Align needs 2 objects (or 1 with To scene); distribute needs 3.

Virtualization: none. The panel draws no list or canvas; its selection is read through `qry:selection.get` and sent as one command payload, so no window or limit applies.

### States

| State | Text |
|---|---|
| No scene (Empty) | "No active scene." |
| Too few objects (Disabled) | "Align needs two objects, or one with To scene. Distribute needs three." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Stale | The settings keep the last `qry:scene.snap` answer, with no text, until the answer for the new `AppState::epoch` arrives |
| Error | `scene.<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Each align button with one object selected: "Align needs two objects, or one with To scene."; each distribute button with fewer than three objects: "Distribute needs three."; Snap to grid with no active scene: "No active scene" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Snap to grid | `cmd:scene.snap_set` | a scene is active |
| Align left | `cmd:scene.object_align` | two or more objects selected |
| Distribute horizontally | `cmd:scene.object_distribute` | three or more objects selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Ctrl+Shift+L, C, R, T, M, B align; Ctrl+Shift+H and Ctrl+Shift+V distribute with equal gaps; the snap toggles are checkboxes reachable by Tab.

Keymap context: the chords of this panel (Ctrl+Shift+L, C, R, T, M, B, H and V) are default bindings of commands in the keymap context `Panel:ui:panel.scene_align_snap`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18). The browser profile binds none of Ctrl+Shift+C, T, B, M and R, which browsers use for developer tools, reopen closed tab, bookmarks bar, profile switch and hard reload; the Align centre horizontal, Align top, Align bottom, Align middle and Align right buttons are reached with Tab.

### Accessibility

Toggles are `checkbox` controls; the button groups are `toolbar` roles. A refused action announces its error through an assertive live region. Each align and distribute button names its operation and its shortcut, and a disabled button names its reason, so no state is shown by colour alone. Reduced motion: no easing applies; the snapped values change at once.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1458 — Snap, align and distribute commands
- **Statement:** Changing a snap setting sends one `cmd:scene.snap_set`; each align or distribute button sends one `cmd:scene.object_align` or `cmd:scene.object_distribute` with the selected objects and the reference; insufficient selection sends nothing.
- **Priority:** must

#### AC-UI-1458.1 — Envelopes
- **Criterion:** Toggling Objects, pressing Align Left on 3 objects and Distribute H gaps on 3 objects send `scene.snap_set`, `scene.object_align` and `scene.object_distribute` once each.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_objects(3), selection(3)].
do := [toggle(objects_snap()), press(align_left()), press(distribute_h_gaps())].
expect := [envelope_kinds == ["scene.snap_set", "scene.object_align", "scene.object_distribute"]].
```

#### AC-UI-1458.2 — Insufficient selection
- **Criterion:** With one object selected, Align to Selection and Distribute are disabled with the stated text and send nothing; forcing the command returns `err:scene.align_insufficient` which the panel shows.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_objects(3), selection(1)].
do := [press(align_left()), force_command_align()].
expect := [buttons_disabled == true, envelopes_from_press == 0, error_line_code == "scene.align_insufficient"].
```

### REQ-UI-1459 — Snap panel layout
- **Statement:** The panel matches its wireframe, and the displayed snap settings equal `qry:scene.snap`.
- **Priority:** must

#### AC-UI-1459.1 — Layout golden
- **Criterion:** The panel matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_align_snap"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1459.1")).
tolerance := exact.
```

#### AC-UI-1459.2 — Displayed equals stored
- **Criterion:** After `cmd:scene.snap_set`, undo and redo, the displayed settings equal the query result each time.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [snap_settings_changed()].
do := [undo(), redo()].
expect := [displayed_after_undo == query_after_undo, displayed_after_redo == query_after_redo].
```

### REQ-UI-1225 — Snap panel states, sizes and keymap context
- **Statement:** The snap panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and on the browser profile its align chords bind none of the browser-reserved chords, which are reached with Tab to their buttons.
- **Priority:** must

#### AC-UI-1225.1 — States, sizes and browser bindings
- **Criterion:** The group rectangle is 1580, 481, 340, 575 at 1920x1080, 1026, 481, 340, 263 at 1366x768 and the rail 1000, 56, 24, 560 at 1024x640 (overlay 200 by 560), at tolerance 0; with one object selected Align Left is disabled with "Align needs two objects, or one with To scene." and sends zero envelopes; on the browser profile the bindings of Ctrl+Shift+C, T, B, M and R count 0, and Ctrl+Shift+L resolves to `scene.object_align(left)` in `Panel:ui:panel.scene_align_snap`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_objects(3), selection(1), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), press(align_left()), read_keymap_bindings(["Ctrl+Shift+C", "Ctrl+Shift+T", "Ctrl+Shift+B", "Ctrl+Shift+M", "Ctrl+Shift+R"]), read_keymap_binding("Ctrl+Shift+L")].
expect := [rect_1920 == (1580, 481, 340, 575), rect_1366 == (1026, 481, 340, 263), rail_1024 == (1000, 56, 24, 560), overlay_1024 == (200, 560), align_left_disabled_text == "Align needs two objects, or one with To scene.", envelopes_from_press == 0, reserved_bindings_count == 0, binding_ctrl_shift_l == "scene.object_align(left)", keymap_context == "Panel:ui:panel.scene_align_snap"].
```

### TEST-UI-1458 — Snap, align and distribute commands
- **Verifies:** AC-UI-1458.1, AC-UI-1458.2
- **Method:** ui-interaction

### TEST-UI-1459 — Snap panel layout
- **Verifies:** AC-UI-1459.1, AC-UI-1459.2
- **Method:** ui-interaction

### TEST-UI-1225 — Snap panel states, sizes and browser bindings
- **Verifies:** AC-UI-1225.1
- **Method:** ui-interaction
