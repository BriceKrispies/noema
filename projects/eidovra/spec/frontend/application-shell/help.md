# Help text: tips, explainers, the explain key and the MCP query

Owner: UI. Added by WG-6857 (ADR-1553). The appearance and behaviour of the tooltip and the explainer are in `design-system/chrome.md` section 3; this file is where
their text comes from, how the explain key is bound, how an agent reads the text, and the requirements that tie them together.

## 1. What this file defines

Every interactive node of `std.ui` carries `tip` (short) and `help` (long) text, and `Hint` nodes carry them for regions that are not controls (Noema `docs/design/std-ui-tooltips.md`).
The application gives them through two definitions, `help.tip(K)` and `help.text(K)`, of one integer key `K`. For a node with an id, `K` is that id: ids are one namespace across
widgets and menu entries (the host refuses a repeated id), so the table needs no second key. A `Hint` has no id, so its key is one of the reserved keys of section 2.

`help.tip(K)` is the tooltip text; an empty tip makes the host show the node's accessible label, which is the rule that gives every element a tooltip (`chrome.md` section 3.1). A tip
that carries a shortcut ends with a tab and the chord (`Pencil\tB`). `help.text(K)` is the explainer text, in the four sections of `chrome.md` section 3.5, separated by a blank line; an
empty text means no explainer, and the explain key does nothing on that element.

## 2. Keys

| Keys `K` | Elements | Tip | Text |
|---|---|---|---|
| 100 to 123 | the 24 tool strip buttons (`100 + slot`, `pixel-edit.md` section 3; slot 6 Select by colour and slot 9 Brush are tools since ADR-1552, with no default key) | section 5 (hand written, with the default chord) | section 5 |
| 200 to 203 | the four option chips of the Pencil | the label | none yet (section 7) |
| 1001 to 17999 | menu entries (`menus-*.md`; the thousand is the menu) | the label | `help.menu_text` of `help-menus.md`, generated from the menu tables |
| 20100 to 20204, 20210 | the layer, document and palette rows of the properties and palette panels | the label | `help.class_text` |
| 21000 to 21255 | palette swatches | the label | `help.class_text` |
| 36000 + R, 40000 to 40001 + 2R, 41000 + R, 1000000 + 1000R + C | the layer rows of the timeline and their visibility, lock, layer mode and cel controls (ADR-1648) | the label | `help.class_text` |
| 42000 to 42042 | the timeline toolbar and the header's column toggles | written by the view (`view.timeline_tool_tip`: action, reason, key) | `help.class_text` |
| 50000 to 50099 | dialog fields and buttons (`runtime.md` section 2.2) | the label | none yet (section 7) |
| 60000 | the canvas | the label | `help.class_text` |
| 71000 to 71003 | the status-bar segments (`Hint`: application, tool, selection, agent access) | the label | `help.status_text` |
| 90000 + I | the menu bar titles (`I` is the menu index) | the label | none yet (section 7) |

A key outside the table has an empty tip and no text. Keys are never shown to the user.

## 3. Where the text is put on nodes

Every definition that builds a node of section 2 passes `help.tip(K)` and `help.text(K)` as its last two fields (ADR-1553): the tool strip (`view.tool_node`), the context bar chips
(`view.context_node`), the dialog controls (`view.modal_button`, the fields of the dialogs), the menu rows and menu titles (`menu.*.item`, `view.menus`), the layer, palette, properties
and timeline rows, and the canvas. The four status-bar segments each have a `Hint` over their slot (`view.status_hint`, `view-models.md`). `view.with_draft` keeps the `tip` and `help` of the
`Field` or `Number` it replaces. A `Sub` entry has an empty tip and text: it shows its label. The classes of `chrome.md` section 3.2 that the view does not draw yet (rulers, guides,
slice and tile edges, panel headers) get their `Hint` in the definition that draws them, with a key of the reserved range 72000 to 79999; that range is empty today.

## 4. The explain key

The explain key is the keymap binding of the command `cmd:ui.explain` in the context `Tooltip` (`application-shell/focus-and-keyboard.md` section 4.1). Its default is `F1`. `F1` is also bound,
in the context `Global`, to `cmd:ui.palette_open` with the Settings chip (`workspaces/cross-workspace-ui.md` section 1); the two do not conflict, because `Tooltip` exists only while a tooltip target
exists and tooltips are on (`chrome.md` section 3.4), and the resolver looks it up before `Global`. The command may be bound only to a function key `F1` to `F12`, alone or with `Mod`, `Shift` or
`Alt`; another key is refused with `err:prefs.value_out_of_range`. A letter or the `Escape` key would collide with typing and with the collapse key.

### cmd:ui.explain — Expand or collapse the tooltip of the element under the pointer

- **Satisfies:** REQ-UI-2220
- **Gating:** REQ-UI-2220
- **Effects:** none
- **Limits:** none
- **Payload:** none
- **Result:** none. The window host expands the tooltip of the current target to its explainer, or collapses it (`chrome.md` section 3.4); the state of the tooltip is the host's and is never part of `AppState`, so the command changes no state and is not recorded.
- **Errors:** none
- **Undo:** none
- **Surfaces:** the keymap (`Tooltip` context, default `F1`); the Keyboard Shortcuts dialog row "Explain the element under the pointer"; no menu row

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(State, none(), [])` | `REQ-UI-2220` |

`ui.explain_key(State)` is the host's name of the chord of this command in the profile in use: the last stored user record of `cmd:ui.explain` in the context `Tooltip` of the keymap of that
profile (`preferences.md` of the keymap fold, `editor/pixel-editor/shortcuts/index.md` section 2.3) when one exists and its key is a function key, otherwise `F1`. The host reads it as `[Ctrl+][Shift+][Alt+]F<n>`
(`Mod` is Ctrl in the host's names). The same definition feeds `Style.tooltips.expand_key` in `ds.style` (`design-system/egui-mapping.md` section 6).

```noema ui.explain
def ui.keymap_profile :: app_state -> keymap_profile.
ui.keymap_profile(State) := case(profile(capabilities(startup(session(State)))), [ Browser() => Browser(), _ => Native() ]).

def ui.fkey_text :: key_code -> str.
ui.fkey_text(K) :=
    case(K, [ F1() => "F1", F2() => "F2", F3() => "F3", F4() => "F4", F5() => "F5", F6() => "F6"
            , F7() => "F7", F8() => "F8", F9() => "F9", F10() => "F10", F11() => "F11", F12() => "F12", _ => "" ]).

def ui.explain_chord_text :: chord -> str.
ui.explain_chord_text(C) :=
    str.concat(str.concat(( mod_key(mods(C)) -> "Ctrl+" ; "" ), ( shift(mods(C)) -> "Shift+" ; "" )),
               str.concat(( alt(mods(C)) -> "Alt+" ; "" ), ui.fkey_text(key(C)))).

def ui.explain_binds :: app_state -> array(keymap_entry).
ui.explain_binds(State) :=
    case(map.find(keymap(prefs(ui(State))), ui.keymap_profile(State)),
         [ None() => array.empty()
         , Some(Pm) => array.filter(binds(Pm),
                           E => command(E) == CommandRef("ui.explain") and context(E) == Tooltip() and \+ (ui.fkey_text(key(chord(E))) == "")) ]).

def ui.explain_key :: app_state -> str.
ui.explain_key(State) :=
    ( array.len(ui.explain_binds(State)) == 0
      -> "F1"
      ; ui.explain_chord_text(chord(array.at(ui.explain_binds(State), array.len(ui.explain_binds(State)) - 1))) ).

def ui.f1_without_target :: command_ref.
ui.f1_without_target := CommandRef("ui.palette_open").

def ui.f1_with_target :: command_ref.
ui.f1_with_target := CommandRef("ui.explain").
```

## 5. The tools

The tip of a tool button is its label and its default chord (`editor/pixel-editor/tools/navigation-picking.md` section 6), joined by a tab. The explainer is written for the button and follows
`chrome.md` section 3.5. The chords here are the defaults; the Keyboard Shortcuts dialog shows the current ones, and a rebinding is not reflected in the tip text of this table (section 7).

```noema help.tools
def help.tool_tip :: int -> str.
help.tool_tip(K) :=
    ( K == 0 -> "Move\tV"
    ; K == 1 -> "Rectangular marquee\tM"
    ; K == 2 -> "Ellipse select\tShift+M"
    ; K == 3 -> "Lasso\tQ"
    ; K == 4 -> "Polygonal lasso\tShift+Q"
    ; K == 5 -> "Magic wand\tW"
    ; K == 6 -> "Select by colour"
    ; K == 7 -> "Pencil\tB"
    ; K == 8 -> "Eraser\tE"
    ; K == 9 -> "Brush"
    ; K == 10 -> "Spray\tShift+B"
    ; K == 11 -> "Paint bucket\tG"
    ; K == 12 -> "Gradient\tShift+G"
    ; K == 13 -> "Line\tL"
    ; K == 14 -> "Rectangle\tU"
    ; K == 15 -> "Ellipse\tShift+U"
    ; K == 16 -> "Blur\tR"
    ; K == 17 -> "Jumble"
    ; K == 18 -> "Eyedropper\tI"
    ; K == 19 -> "Slice\tShift+C"
    ; K == 20 -> "Draw tiles"
    ; K == 21 -> "Hand\tH"
    ; K == 22 -> "Zoom\tZ"
    ; "Text\tT" ).

def help.tool_text :: int -> str.
help.tool_text(K) :=
    ( K == 0 -> "Moves the selected pixels, or the whole cel when nothing is selected.\n\nDrag on the canvas. Hold Shift to keep the movement to a straight line, and the arrow keys nudge by one pixel.\n\nManual: Tools, Move."
    ; K == 1 -> "Selects a rectangle of pixels.\n\nDrag on the canvas. Hold Shift to add to the selection and Alt to subtract from it.\n\nManual: Selection, Rectangular marquee."
    ; K == 2 -> "Selects an ellipse of pixels.\n\nDrag on the canvas from corner to corner of the ellipse. Hold Shift to add and Alt to subtract.\n\nManual: Selection, Ellipse select."
    ; K == 3 -> "Selects the pixels inside a shape you draw freehand.\n\nPress and drag around what you want, then release to close the shape.\n\nManual: Selection, Lasso."
    ; K == 4 -> "Selects the pixels inside a polygon.\n\nClick to place each corner and click the first corner or press Enter to close it.\n\nManual: Selection, Polygonal lasso."
    ; K == 5 -> "Selects the connected pixels of one colour.\n\nClick a pixel. Hold Shift to add the region to the selection.\n\nManual: Selection, Magic wand."
    ; K == 6 -> "Selects every pixel of the colour under the pointer, wherever it is in the cel, within the tolerance.\n\nClick a pixel. Hold Shift to add to the selection and Alt to subtract. The tolerance and the sampled source are in the tool options bar.\n\nManual: Selection, Select by colour."
    ; K == 7 -> "Draws single pixels in the foreground colour.\n\nClick for one pixel, or drag for a stroke. Hold Shift to draw a straight line from the last pixel.\n\nManual: Tools, Pencil."
    ; K == 8 -> "Erases pixels to transparent, or to the background colour on a background layer.\n\nDrag on the canvas. Hold Shift for a straight line.\n\nManual: Tools, Eraser."
    ; K == 9 -> "Paints with a custom brush from the project's brush library.\n\nDrag on the canvas. Pick the brush in the brushes panel; a built-in round brush is the Pencil's, not this tool's.\n\nManual: Tools, Brush."
    ; K == 10 -> "Sprays scattered pixels of the foreground colour.\n\nHold and drag on the canvas. The size and the spray density are in the tool options bar.\n\nManual: Tools, Spray."
    ; K == 11 -> "Fills a connected area with the foreground colour.\n\nClick inside the area. Hold Shift to fill every pixel of the same colour in the cel.\n\nManual: Tools, Paint bucket."
    ; K == 12 -> "Fills an area with a gradient from the foreground to the background colour.\n\nDrag from where the gradient starts to where it ends.\n\nManual: Tools, Gradient."
    ; K == 13 -> "Draws a straight line.\n\nDrag from the start to the end. Press Shift+L to draw a curve instead.\n\nManual: Tools, Line."
    ; K == 14 -> "Draws a rectangle outline.\n\nDrag from corner to corner. Press U again to draw it filled.\n\nManual: Tools, Rectangle."
    ; K == 15 -> "Draws an ellipse outline.\n\nDrag from corner to corner of its bounding box. Press Shift+U again to draw it filled.\n\nManual: Tools, Ellipse."
    ; K == 16 -> "Blurs the pixels under the brush.\n\nDrag over the area. Press R again to smudge with the Jumble tool instead.\n\nManual: Tools, Blur."
    ; K == 17 -> "Shuffles the pixels under the brush.\n\nDrag over the area. It shares its key with Blur.\n\nManual: Tools, Jumble."
    ; K == 18 -> "Picks the colour under the pointer as the foreground colour.\n\nClick a pixel. Hold Alt with another tool to pick without switching.\n\nManual: Tools, Eyedropper."
    ; K == 19 -> "Creates and edits slices: named rectangles of the sprite that export separately.\n\nDrag on the canvas to make a slice, and drag its handles to resize it.\n\nManual: Slices."
    ; K == 20 -> "Draws tiles on a tilemap layer. Available only while the active layer is a tilemap.\n\nPick a tile in the tiles panel and click or drag on the canvas.\n\nManual: Tilemaps."
    ; K == 21 -> "Pans the view of the sprite.\n\nDrag on the canvas. Hold Space with any tool to pan without switching.\n\nManual: View, Hand."
    ; K == 22 -> "Zooms the view of the sprite.\n\nClick to zoom in and hold Alt to zoom out, or drag to zoom to a rectangle.\n\nManual: View, Zoom."
    ; "Writes text into the active cel.\n\nClick on the canvas to place the text box, type, and confirm with Enter. Drawing the text is a gap of its own (WG-6907).\n\nManual: Text tool." ).
```

## 6. Other classes and the status bar

```noema help.classes
def help.status_text :: int -> str.
help.status_text(K) :=
    ( K == 0 -> "The state of the application: what it is doing now, a job in progress or the last error.\n\nManual: The status bar."
    ; K == 1 -> "The tool in use. Pick another from the tool strip or by its key.\n\nManual: Tools."
    ; K == 2 -> "The size of the selection in pixels, or \"No selection\".\n\nManual: Selection."
    ; "Whether an agent is connected through MCP, and how many sessions are open. Click to open the agent activity view.\n\nManual: Agent access." ).

def help.class_text :: int -> str.
help.class_text(K) :=
    ( K == 60000 -> "The sprite. Draw on it with the active tool.\n\nScroll or use the Zoom tool to change the view, and hold Space to pan.\n\nManual: The canvas."
    ; K >= 21000 and K < 21256 -> "A colour of the palette. Click to make it the foreground colour.\n\nManual: Palettes."
    ; K >= 36000 and K < 37000 -> "A layer of the sprite. Click to make it the active layer; Ctrl-click adds it to the selection, Shift-click selects a range. Double-click the name for its properties (Shift+P).\n\nManual: Timeline, layers."
    ; K >= 40000 and K < 41000 -> "The visibility or the lock of a layer. Click to toggle it.\n\nManual: Timeline, layers."
    ; K >= 41000 and K < 42000 -> "The layer mode: normal, continuous or linked. Click to change it; it decides which cels a new frame gets.\n\nManual: Timeline, layers."
    ; K >= 42000 and K < 42050 -> "A control of the timeline: playback, new frames and layers, onion skin, loop and zoom.\n\nManual: Timeline."
    ; K >= 1000000 -> "A cel: the image of one layer in one frame. Click to select it.\n\nManual: Timeline, cels."
    ; "" ).

def help.tip :: int -> str.
help.tip(K) := ( K >= 100 and K =< 123 -> help.tool_tip(K - 100) ; K >= 300 and K < 350 -> str.concat("Show ", preset.pixel_edit.tab_title((K - 300) / 10, (K - 300) rem 10)) ; "" ).

def help.text :: int -> str.
help.text(K) :=
    ( K >= 100 and K =< 123 -> help.tool_text(K - 100)
    ; K >= 1000 and K < 18000 -> help.menu_text(K)
    ; K >= 71000 and K =< 71003 -> help.status_text(K - 71000)
    ; help.class_text(K) ).
```

The text of the menu entries is in `help-menus.md`, which `tools/eidovra-spec/help_table.py` writes from the menu tables (so a description is written once, in its menu file). `help_table.py --check` fails when the file is stale.

## 7. What still needs text

| Class | Count | State |
|---|---|---|
| Menu entries with no description row | listed in `help-menus.md`, "Entries without text" | no explainer; the label is the tip. The Tools menu's tool rows (14001 and on) are the largest group: their help is the tool text of section 5 and is to be wired by name |
| Menu bar titles (`90000 + I`), option chips (200 to 203), dialog controls (50000 to 50099), property rows (20000 to 20210) | 18, 4, about 30, 6 | tip is the label; no explainer |
| Tips of the tool strip show the default chord | 23 | a rebound tool key is not reflected; the chord is to be read from the keymap (`ui.keymap_rows`) by a follow-up |
| Reserved `Hint` keys 72000 to 79999 (rulers, guides, panel headers, slice and tile edges) | 0 drawn | the view draws none of these yet |

## 8. The query: `qry:ui.help_text`

Agents read the same text. The query is the MCP parity of the tooltip: an agent that is asked what a control does reads what a person reads.

### qry:ui.help_text — The tip and the explainer of an element

- **Satisfies:** REQ-UI-2221
- **Gating:** REQ-UI-2221
- **Limits:** none
- **Parameters:** `{ id: u32 }` (the id of an interactive node, or a reserved key of section 2)
- **Result:** `HelpText { id: u32, tip: String, text: String, key: Option<String> }`: the tip (the label when the table gives none is left to the caller: `tip` is the table's text, possibly empty), the explainer text (possibly empty) and the current explain key as `[Ctrl+][Shift+][Alt+]F<n>`
- **Errors:** none (an id with no table row returns empty text)
- **Answered by:** `ui_queries::help_text` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.help_text(State, Id))` | `REQ-UI-2221` |

```noema ui.help_text
def ui.help_text :: app_state -> int -> help_text.
ui.help_text(State, Id) := HelpText(Id, help.tip(Id), help.text(Id), Some(ui.explain_key(State))).
```

### type:HelpText

- **Owner:** UI

```rust
pub struct HelpText { pub id: u32, pub tip: String, pub text: String, pub key: Option<String> }
```

## 9. Requirements

### REQ-UI-2220 — The explain key

- **Statement:** With a tooltip target, the command `cmd:ui.explain` in the context `Tooltip` expands the tooltip to the explainer and collapses it again; it is bound to `F1` by default, is rebindable to any function key with the modifiers, and does not shadow the Global `F1` when there is no target (`chrome.md` section 3.4).
- **Priority:** must

#### AC-UI-2220.1 — Resolution of F1

- **Criterion:** In the default keymap, `F1` resolves to `cmd:ui.explain` in the context `Tooltip` and to `cmd:ui.palette_open` in the context `Global`, and no binding of the contexts `Canvas`, `Timeline` or `Hold` uses `F1`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.f1_with_target == CommandRef("ui.explain") and ui.f1_without_target == CommandRef("ui.palette_open")).
evidence := concrete.
```

#### AC-UI-2220.2 — Rebinding

- **Criterion:** After `cmd:prefs.keymap_bind` binds `cmd:ui.explain` in the context `Tooltip` to `Shift+F2`, `ui.explain_key` is `Shift+F2`; a binding to a letter is refused with `err:prefs.value_out_of_range`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.explain_key(ui.state_with_explain_bound("Shift+F2")) == "Shift+F2" and ui.explain_bind_letter_error == Err("prefs.value_out_of_range")).
evidence := concrete.
```

### REQ-UI-2221 — Help text for every element, for people and agents

- **Statement:** Every interactive element has a tooltip text, the elements of the table of section 2 have the text that table gives, the menu rows' text is generated from their menu tables, `qry:ui.help_text` returns what the screen shows, and the settings of `chrome.md` section 3.3 are in Preferences.
- **Priority:** must

#### AC-UI-2221.1 — Every node carries its text

- **Criterion:** For every node of the classes of `chrome.md` section 3.2 in the frame of `app.view`, the node's `tip` equals `help.tip` of its key and its `help` equals `help.text` of its key.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, ui.help_node, holds(ui.node_tip(N) == help.tip(ui.node_key(N)) and ui.node_help(N) == help.text(ui.node_key(N)))).
evidence := static("the frame of app.view, every node of the classes of chrome.md section 3.2").
```

#### AC-UI-2221.2 — The query shows what the screen shows

- **Criterion:** For every key of section 2, `qry:ui.help_text` returns the `tip` and `text` that the node with that key carries in the frame.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ui.help_key, holds(ui.help_text(ui.sample_state, K) == HelpText(K, help.tip(K), help.text(K), Some(ui.explain_key(ui.sample_state))))).
evidence := exhaustive.
```

#### AC-UI-2221.3 — The generated table is current

- **Criterion:** `tools/eidovra-spec/help_table.py --check` succeeds: `help-menus.md` is what the script writes from the menu tables.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(help_table.check_exit == 0).
evidence := static("tools/eidovra-spec/help_table.py --check").
```

#### AC-UI-2221.4 — Settings

- **Criterion:** `cmd:prefs.set` with `Tooltips` stores the three settings; a delay above 2000 or not a multiple of 50 is `err:prefs.value_out_of_range`; `ds.style` copies them to `Style.tooltips`, and `cmd:prefs.reset` of the Appearance group restores the defaults on, 500 ms and on.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.style_tip_delay(ui.after_tooltips_set(250)) == 250 and ui.tooltips_set_error(2050) == Err("prefs.value_out_of_range") and ui.tooltips_after_reset == TooltipPrefs(true, 500, true)).
evidence := concrete.
```

## 10. Testing requirements

### TEST-UI-2220 — Help text and the explain key

- **Verifies:** AC-UI-2220.1, AC-UI-2220.2, AC-UI-2221.1, AC-UI-2221.2, AC-UI-2221.3, AC-UI-2221.4
- **Method:** unit and static analysis, and the running application: `noema-app window --drive` hovers a tool strip button (the tooltip shows its label and chord) and presses `F1` (the explainer shows its text), and the screenshots are kept in the ledger of WG-6857.
