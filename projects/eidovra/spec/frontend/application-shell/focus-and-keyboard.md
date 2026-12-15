# Keyboard focus and keyboard routing

Owner: UI. Requirements `REQ-UI-090` to `REQ-UI-096`. Decision: ADR-0957 (one focus region at a time; text fields suppress
unmodified shortcuts; Escape closes the innermost transient first). Storage: `UiState::focus` (types.md §1, `FocusRegion`).
Default chords: ADR-0497 through menus-predicates.md §4; browser alternatives: ADR-0903.

## 1. Focus state

- Exactly one `FocusRegion` is the focus owner whenever a region is visible (INV-UI-003). It is in `UiState::focus`.
- Focus is set by: a pointer press in a region (the region under the pointer, if focusable); a keyboard command of §3; opening a panel
  or a modal (the modal or panel becomes focused); closing a focused region (docking.md §9.1); a window activation.
- When the focused region stops being visible (its panel closed, its document closed, it was collapsed to a strip, or fullscreen
  `Canvas` hid it), focus moves to the first region of §2 that is visible, with the document or panel nearest the removed one preferred
  when the removal came from docking.md §9.1.

```
           pointer press / F6 / Shift+F6 / open / close
 any region ----------------------------------------------> focused region (exactly one)
 modal open  --> Modal(top)   (return_focus recorded)
 palette open --> Palette     (return_focus recorded)
 modal or palette close --> return_focus if still visible, else first visible region in §2
```

## 2. Focus order

The focus order is the list below, filtered to visible regions:

1. `MenuBar`
2. `ToolStrip`
3. `ContextBar` (visible when it has content)
4. The dock groups in tree order: root first (depth-first, first child before second), then floating windows from bottom to top. Each group
   is one region, represented by its active tab (`Panel(p)` or `Document(id)`). A group whose tab strip is collapsed is still one region.
   With an empty root, the single region is `Workspace`. A group drawn as an icon rail (docking.md §10b) is one region like any group, at its tree position; while its overlay is open the region is `RailOverlay(group)`.
5. `StatusBar`

This is the one F6 order of the shell (DEF-UI-R11-544). The viewport is the `Document` region of the Document group in item 4, not a separate item, and the tool strip comes before the context bar. `frontend/workspaces/index.md` section 18 cites this section and states no order of its own.

`F6` moves to the next region in this order, wrapping after the last; `Shift+F6` moves to the previous one. Both are ignored while a
modal or the palette is open (focus stays in the modal and its trap applies).

## 3. Focus commands

| Input | Result |
|---|---|
| `F6` | focus next region (§2) |
| `Shift+F6` | focus previous region |
| `F10` | focus `MenuBar` and open its first menu, the File menu |
| `Shift+F10` or the `ContextMenu` key | open the context menu of the focused region, if it has one (docking.md, window-and-chrome.md §9) |
| `Escape` | §6 |

The shell's focus commands are not domain commands. Setting focus through `cmd:ui.focus_set` from MCP or the palette follows the same rules and
refuses a region that is not visible with `err:ui.focus_target_missing`.

## 4. Keyboard routing

Each key event is offered to the first handler in this order; the first handler that consumes it ends routing:

1. **Palette**: if the palette is open, the palette consumes all keys except those it does not use (§5 of command-palette.md), which fall through.
2. **Modal**: if a modal is open, the top modal consumes `Tab`, `Shift+Tab`, `Enter`, `Escape`, and any key its focused control uses. Other keys are consumed
   and dropped (the modal is a trap).
3. **Menu**: if a menu or popup is open, the menu consumes arrows, `Enter`, `Escape`, `Home`, `End`; other keys close the menu and continue to step 4.
4. **Shell navigation**: `F6`, `Shift+F6`, `F10`, `Shift+F10`, `ContextMenu` (§3) and the fullscreen and palette chords of §5 are handled here.
5. **Text field**: if the focused widget is a text field (or a numeric field, or a search field), it consumes printable keys, `Backspace`, `Delete`, arrows,
   `Home`, `End`, and the `Mod` chords `Mod+A`, `Mod+C`, `Mod+X`, `Mod+V`, `Mod+Z`, `Mod+Y`. Keys with `Mod` not listed fall through to step 6; unmodified
   shortcut keys never fall through (ADR-0957).
6. **Focused region**: the focused panel or the viewport receives the key. The viewport handles tool keys (ASE keymap) and its own navigation.
   A panel's widget focus inside its region is the panel's business (panels/).
7. **Global keymap**: the keymap of the active profile (menus-predicates.md §4) maps the chord to a command; a bound command is submitted as one envelope.
8. Otherwise the key is unhandled and the platform default applies.

Hold keys (Alt for pan, Space for hand, Ctrl for move, per ADR-0497 §3.1) are modal: while held, they take priority over press bindings in step 6.

### 4.1 Keymap contexts and the resolution order (DEF-UI-R4-498)

A keymap binding names the context in which its chord is looked up. The contexts are the values of `type:KeymapContext`, and the order in which the
resolver looks them up is the order of editor/pixel-editor/shortcuts/index.md §2.2, stated here as the algorithm of steps 6 and 7 above.

### type:KeymapContext

- **Owner:** UI

```rust
/// The context of one key binding. The text forms are `Global`, `Canvas`, `Timeline`, `Timeline:cel`, `Timeline:frame`, `Timeline:layer`, `Timeline:slice`, `Hold` and `Tooltip`.
pub enum KeymapContext {
    Global,
    Canvas,                                  // the viewport (FocusRegion::Document) holds keyboard focus
    Timeline,                                // the timeline panel holds keyboard focus; bindings with no selection kind
    TimelineKind(TimelineSelectionKind),     // the timeline holds focus and its selection has this kind
    Hold,                                    // hold-only bindings (shortcuts/index.md §3)
    Tooltip,                                 // exists only while a tooltip target exists and tooltips are on; holds `cmd:ui.explain` and nothing else (WG-6857, ADR-1553, chrome.md section 3.4)
}

pub enum TimelineSelectionKind { Cel, Frame, Layer, Slice }
```

`cmd:prefs.keymap_bind` carries `context: KeymapContext` (default `Global`; commands-queries.md §4). The selection kind of the timeline is the variant of
the primary selection item (`UiState.selection_primary`, `qry:selection.get`): `SelectionTarget::Cel` gives `Cel`, `Frame` gives `Frame` and `Layer` gives
`Layer`; the `Slice` kind is the slice selection that the timeline reports from its slice rows (editor/pixel-editor/timeline/behaviour.md §2). A timeline with no selection has
no kind, and the `Timeline:<kind>` contexts are then skipped.

**Resolution order.** For a key event that reaches steps 6 and 7 of §4 (no palette, modal, menu, shell-navigation or text-field handler consumed it), the
resolver looks the chord up in these contexts, in this order, and runs the first command it finds; the event is then consumed and no later context is looked at:

1. the bindings of the active tool (the tool keys of the ASE keymap, which apply while the viewport has focus),
2. `Canvas`, when the focused region is `FocusRegion::Document` (the viewport),
3. `Timeline:<kind>` for the kind of the timeline's selection, when the focused region is the timeline panel and its selection has a kind,
4. `Timeline`, when the focused region is the timeline panel,
5. `Global`.

Within one context a chord has at most one command (INV-UI-009, shortcuts/index.md §2.1). A chord bound in a more specific context shadows the same chord
in every later context, and only in the focused region; the shadowed command is still reached by its menu row or the palette.

**Delete.** `Delete` is bound once in each context (the table of shortcuts/index.md §5): with the viewport focused (`Canvas`) it issues `cmd:image.clear`, which clears the
masked pixels of the active cel and keeps the selection; with the timeline focused it issues the command of the selection kind, `cmd:cel.delete` for `Timeline:cel`,
`cmd:frame.delete` for `Timeline:frame`, `cmd:layer.delete` for `Timeline:layer` and `cmd:slice.delete` for `Timeline:slice`. In no other region does `Delete` reach
one of these commands. The resolver is a pure function of the chord, the keymap profile, `UiState.focus` and `MenuContext.timeline_selection_kind` (types.md §5; view-models.md §3.2), so it needs no boundary state.

**Digit keys.** With the viewport focused (`Canvas`), the bare keys `1` to `6` issue `cmd:viewport.set_zoom` with `step: Level(1)`, `Level(2)`, `Level(4)`, `Level(8)`, `Level(16)` and `Level(32)` and
`anchor: ViewCentre` (REQ-ASE-807, ADR-1151). They are the chords shown on the rows `ui:menu.view.zoom_level_1` to `ui:menu.view.zoom_level_32`
(menus-file-edit-view-image-layer-select.md §3). A focused text field consumes the digit at step 5 of §4, so the zoom does not change while a field is typed in.

## 5. Shell global chords

| Command or action | Native | Browser alternative | Notes |
|---|---|---|---|
| Command palette (`cmd:ui.palette_open`) | `Mod+Shift+A` | `Mod+Alt+Shift+A` | not reserved by any browser in the table of platforms/browser-host.md §9.1 |
| Command palette, second chord (`cmd:ui.palette_open`) | `Mod+Space` (not bound on macOS, where the system reserves it) | `Mod+Space` (not bound on macOS) | the pixel editor's Run Command chord, Ctrl+Space (editor/pixel-editor/parity-gaps/input-run-command.md §2.1) |
| Canvas fullscreen toggle (`cmd:ui.fullscreen_set`) | `Mod+Shift+F` | same | |
| Window fullscreen toggle | `F11` | not bound (View menu row only) | browser-host.md §9.1 reserves F11; ADR-0903 |
| Next region / previous region | `F6` / `Shift+F6` | same | |
| Focus menu bar | `F10` | same | |
| Context menu of focus | `Shift+F10` | same | |
| Next document / previous document | `Mod+Tab` / `Mod+Shift+Tab` | `Mod+Alt+Right` / `Mod+Alt+Left` | documents-and-fullscreen.md §1 |

`Mod+Shift+A` and `Mod+Alt+Shift+A` are Eidovra defaults; they are recorded as a decision in menus-predicates.md §4.

## 6. Escape order (ADR-0957)

`Escape` acts on the first of the following that exists, and does nothing else. This is the single precedence of ADR-0957; accessibility/keyboard-focus.md
cites it and does not restate it.

1. the palette: closes it (`cmd:ui.palette_close { ran: None }`);
2. the topmost modal: closes it with `Cancel` (`cmd:ui.modal_close`);
3. an open menu, popup, context menu, or tooltip: closes it;
4. the open icon-rail overlay (`UiState.rail_overlay` is `Some`): closes it (`cmd:ui.rail_overlay_set { group: None }`) and returns focus to its `return_focus` (docking.md §10b);
5. `FullscreenMode::Canvas`: sets it to `Off` (`cmd:ui.fullscreen_set { mode: Off }`); the same key in the browser is handled by the browser
   (documents-and-fullscreen.md §4.2);
6. a drag or splitter gesture in progress (docking.md §8): cancels it without a command (ADR-0956).

Window fullscreen is not left by Escape in any host; it is left by its toggle (F11 on native, the View menu row in the browser). Escape never
reaches a panel or the viewport as a command while any of 1 to 5 applies; it reaches the focused region only when none applies. A floating window is not an overlay and is never closed by Escape.

Note: a gesture (6) cannot coincide with a palette or modal (1 and 2) because opening either ends the gesture.

## 7. Focus ring

- The focus ring is the single focus indicator of `frontend/design-system/color.md` section 5 and `tokens.md` section 10: a
  1 pt outline in `ThemeColors::focus_ring` (width `Strokes::focus_w`), whose inner edge is 1 pt outside the focused region's
  rectangle (for a panel, its tab strip and body) and whose outer edge is 2 pt outside it. No shell surface draws a second
  focus outline or a different focus colour.
- The ring is visible exactly when keyboard modality is set (`UiState.keyboard_modality = true`; default `false`, session-only, never persisted). The flag is written by one command: `cmd:ui.focus_set { region, via }` sets it to `via == Keyboard` (commands-queries.md §1). A pointer press sends `via: Pointer`, which hides the ring; the next keyboard focus change, or the first key press in the window, sends `via: Keyboard`, which shows it (ADR-0959 item 4 as refined by ADR-0024).
- Modal controls follow the same rule. No control class, modal or not, shows the ring without keyboard modality.

## 8. Text input and IME

- While an IME composition is active, every key goes to the text field (step 5) and no shortcut fires.
- Pasted text goes to the text field (step 5, `Mod+V`) and never to the viewport unless the viewport is focused and the paste is the clipboard command.
- Dead keys follow the platform; the boundary delivers the composed characters.

## 9. Requirements

### REQ-UI-090 — One focus owner

- **Statement:** At every state, exactly one focus region is set while any region is visible, and it is always a visible region.
- **Priority:** must

#### AC-UI-090.1 — Focus invariant

- **Criterion:** Over 10 000 random interaction sequences (presses, opens, closes, collapses, fullscreen changes), the focus region is visible and set after every step, with 0 violations (INV-UI-003).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, interaction_sequence, holds(array.all(ui.steps_of(Q), T => ui.focus_region_set(ui.state_after(T)) and ui.region_visible(ui.focus_region(ui.state_after(T)), ui.state_after(T))))).
evidence := sampled(gen.InteractionSequence, 10000).
```

### REQ-UI-091 — Region order and F6

- **Statement:** The focus order is the list of §2 filtered to visible regions, and `F6` and `Shift+F6` move through it with wrap-around.
- **Priority:** must

#### AC-UI-091.1 — Cycle

- **Criterion:** For 50 random layouts, pressing `F6` as many times as there are regions returns focus to the starting region, with each intermediate focus equal to the §2 order, and `Shift+F6` reverses it, with 0 exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(50, dock_layout)].
do := [press_f6_times(region_count), press_shift_f6_times(region_count)].
expect := [returns_to_starting_region == true, each_intermediate_focus_equals_section_2_order == true, shift_f6_reverses_f6 == true, exceptions == 0].
```

### REQ-UI-092 — Routing priority

- **Statement:** Keys are routed in the order of §4, and the first handler that consumes a key ends routing.
- **Priority:** must

#### AC-UI-092.1 — Priority matrix

- **Criterion:** For each of the 8 steps of §4 and each of 6 key classes (printable, Mod chord, arrow, F-key, Escape, Enter), the handler that receives the key is the one specified, with 0 exceptions in the 48-cell matrix.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [routing_states(8), key_classes([printable(), mod_chord(), arrow(), f_key(), escape(), enter()])].
do := [offer_each_key_class_to_each_routing_state()].
expect := [cells_with_specified_handler == 48, matrix_cells == 48, exceptions == 0].
```

### REQ-UI-097 — Keymap contexts resolve in a fixed order

- **Statement:** A chord is resolved through the contexts of §4.1 in the order tool, `Canvas`, `Timeline:<kind>`, `Timeline`, `Global`, and `Delete` runs the command of the focused region and selection kind.
- **Priority:** must

#### AC-UI-097.1 — Delete by context

- **Criterion:** For the 6 states (viewport focused; timeline focused with a cel, frame, layer or slice selection; timeline focused with no selection), `Delete` issues respectively `cmd:image.clear`, `cmd:cel.delete`, `cmd:frame.delete`, `cmd:layer.delete`, `cmd:slice.delete` and no command, and no other `Delete` binding of any context runs, with 0 differences over 6 states.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [focus(viewport()), focus(timeline(selection(cel()))), focus(timeline(selection(frame()))), focus(timeline(selection(layer()))), focus(timeline(selection(slice()))), focus(timeline(no_selection()))].
do := [for_each_state(key("Delete"))].
expect := [command_issued_per_state == ["cmd:image.clear", "cmd:cel.delete", "cmd:frame.delete", "cmd:layer.delete", "cmd:slice.delete", none()], other_delete_bindings_run == 0, differences == 0].
```

#### AC-UI-097.2 — Order of the contexts

- **Criterion:** For 500 generated keymaps that bind one chord in a random subset of the 5 contexts of §4.1 and 5 focus and selection states, the command that runs is the one of the first bound context in the order of §4.1 for the state, and no command runs when none of the contexts that apply is bound, with 0 differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, keymap_case, all(F, focus_selection_state, holds(ui.command_run(K, F) == ui.first_bound_command(K, F, ui.applicable_contexts_in_order(F))))).
evidence := sampled(gen.KeymapCase, 500).
```

### REQ-UI-093 — Escape order

- **Statement:** `Escape` acts on the first applicable item of §6 and no other.
- **Priority:** must

#### AC-UI-093.1 — Escape chain

- **Criterion:** For each subset of the six Escape targets of §6 present at once (64 combinations), one Escape closes exactly the first present target in §6 order, with 0 exceptions; when the rail overlay (item 4) closes, `UiState.rail_overlay` is `None` and focus equals the recorded `return_focus` if that region is visible, else the first visible region of §2, in each of the 4 combinations in which it is the first present target.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, escape_presence, holds(ui.escape_closes(P) == ui.first_present_escape_target(P))) & all(P, escape_presence, holds(ui.first_present_escape_target(P) == RailOverlayItem()) => holds(ui.rail_overlay_after_escape(P) == None() and ui.focus_after_escape(P) == (ui.is_visible(ui.return_focus(P), P) -> ui.return_focus(P) ; ui.first_visible_region(P)))).
evidence := [exhaustive, exhaustive].
```

### REQ-UI-094 — Text fields suppress unmodified shortcuts

- **Statement:** While a text field is focused, unmodified shortcut keys are not dispatched to the keymap, and the Mod chords of §4 step 5 are consumed by the field.
- **Priority:** must

#### AC-UI-094.1 — Suppression

- **Criterion:** With a text field focused, each of the 26 letters, 10 digits and 12 F-keys (unmodified) produces no command, and `Mod+Z`, `Mod+C`, `Mod+V` produce no shell command in 100 % of 200 trials.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_field_focused(), keys(letters(26), digits(10), f_keys(12))].
do := [trials(200, press_each([letters(26), digits(10), f_keys(12), "Mod+Z", "Mod+C", "Mod+V"]))].
expect := [commands_for_unmodified_keys == 0, commands_for_mod_z_c_v == 0, share_of_trials_passing == 100].
```

### REQ-UI-095 — Focus ring visibility

- **Statement:** The focus ring (`color.md` section 5, one 1 pt `focus_ring` outline) is shown exactly when keyboard modality is set, on every control, modal or not.
- **Priority:** should

#### AC-UI-095.1 — Ring rule

- **Criterion:** For 200 random pointer and keyboard sequences, the ring is visible after each keyboard focus change and hidden after each pointer press, inside or outside a modal, with 0 exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [random_sequences(200, [pointer(), keyboard()]), contexts([inside_modal(), outside_modal()])].
do := [replay_sequences()].
expect := [ring_visible_after_each_keyboard_focus_change == true, ring_hidden_after_each_pointer_press == true, exceptions == 0].
```

### REQ-UI-096 — IME composition owns the keyboard

- **Statement:** During an IME composition every key goes to the text field, and no shortcut fires until the composition ends.
- **Priority:** must

#### AC-UI-096.1 — Composition

- **Criterion:** In 50 scripted compositions containing shortcut-like keys, no shortcut command is issued during composition, and the committed text is delivered once, in 100 % of runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_compositions(50, shortcut_like_keys())].
do := [compose_each_scripted_composition()].
expect := [shortcut_commands_during_composition == 0, committed_text_delivered_once == true, share_of_runs_passing == 100].
```
