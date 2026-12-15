# Parity gaps: Run Command window, mouse back and forward buttons as bindings, a key that simulates a mouse button

Owner: ASE (area ASE, parity gap files). Identifiers: REQ-ASE-938 to REQ-ASE-941 and TEST-ASE-938 to TEST-ASE-941. Decisions: ADR-1216.
The keymap data and the chord grammar are ASE's (`shortcuts/index.md`); the command palette is UI's (`frontend/application-shell/command-palette.md`); the pointer events are PLAT's (`platforms/types.md` §5). This file adds to each and changes none of their existing rules.

Sources, fetched 2026-12-12. The pixel editor Run Command page (https://pixel-editor.org/docs/run-command/) says that the window opens with View > Run Command or Ctrl+Space, runs any menu command, script or keyboard-shortcut command by name, takes a math expression after a leading `=` and shows its result below the entry (invalid input such as an unclosed parenthesis shows `NaN`), and takes Lua after a leading `@`; the operators, constants and functions it lists are those of §3.2 of this file.
The pull request that added it (https://github.com/pixel-editor/pixel-editor/pull/5393) says that the window searches every command including the variants that carry parameters (each is a separate shortcut entry), that commands that need parameters are filtered out of the list, and that Ctrl+Space was chosen as the default chord; the page does not say what Enter does with a math result, what `log` means, or how Lua errors show.
The release notes (https://www.pixel-editor.org/release-notes/) date the window v1.3.16-beta1, say that v1.3.17-beta1 lets mouse buttons, X1 and X2 included, be assigned to commands, tools and drag values, and that v1.3-beta12 added simulating the mouse wheel with a key. The Keyboard Shortcuts page (https://www.pixel-editor.org/docs/keyboard-shortcuts/) lists the action modifiers "Trigger Left Mouse Button" and "Trigger Right Mouse Button": a key that acts as that button inside the sprite editor; the default menu file (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) declares both actions with no key.
Where these sources are silent the behaviour is an Eidovra decision (ADR-1216).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-938 | The Run Command window: chord, command search with argument variants, and math rows |
| Requirement | REQ-ASE-939 | The script row of the Run Command window |
| Requirement | REQ-ASE-940 | Mouse Back (X1) and Forward (X2) buttons as chord keys |
| Requirement | REQ-ASE-941 | A key that simulates the primary or the secondary mouse button |
| Command | cmd:tool.simulate_button | Press or release the simulated mouse button |
| Query | qry:ui.palette_expression | Evaluate a math expression of the palette |
| Type | type:ExpressionResult | The value of an expression and its text |
| Type | type:SimulatedButton | The simulated button |
| Error | err:tool.simulated_button_held | A different simulated button is already held |
| Error | err:tool.simulated_button_not_held | The simulated button to release is not the held one |

## 2. The Run Command window (REQ-ASE-938)

The Run Command window of pixel editor is the command palette of Eidovra (`frontend/application-shell/command-palette.md`, `ui:menu.window.palette`, `cmd:ui.palette_open`). Four things are added.

### 2.1 Chord

`cmd:ui.palette_open` gains a second default chord, `Mod+Space`, beside `Mod+Shift+A` (browser `Mod+Alt+Shift+A`). `Space` is a key of the grammar of `shortcuts/index.md` §1, so `Mod+Space` is a valid chord. It is Ctrl+Space on Windows, Linux and the web, as in pixel editor. On macOS the chord is Cmd+Space, which the system reserves for Spotlight, so the row is dropped there (`shortcuts/index.md` §4.3, which gains `Mod+Space` on macOS in its list of reserved chords) and the menu row remains the surface there. The chord is opened while a modal is open as `Mod+Shift+A` is: it returns `err:ui.palette_blocked_by_modal`.

### 2.2 Argument variants

pixel editor lists a command with parameters once per keyboard shortcut that carries those parameters. The palette gains the same entries: for each row of the default table of `shortcuts/index.md` §5 that has non-empty `Arguments` (for example `cmd:tool.select` with a tool, `cmd:viewport.set_zoom` with a level), and for each user binding with arguments, the palette has one entry whose command is that command with those arguments. Its title is the title of the command followed by the arguments in parentheses, `<title> (<name>=<value>, ...)` with the names in the sorted order of `KeymapArgs`, its menu path is that of the command's menu row, and running it submits the command's envelope with the arguments filled and no parameter form. Two rows with equal command and equal arguments make one entry.
The entries of commands that need arguments and have no such row are as `command-palette.md` §6 states (a parameter form): Eidovra keeps those entries, which pixel editor filters out.

### 2.3 Math rows

A query whose first character is `=` is an expression, and the palette shows one extra row above the command results, the expression row, with the text of `qry:ui.palette_expression` on the text after the `=`. The command results for such a query are those of the whole query as `command-palette.md` §2 matches it. The expression row has no command: Enter on it does nothing and the palette stays open (decision ADR-1216: the pixel editor's page does not say what Enter does). The query is cut as `command-palette.md` states for every query, so an expression is at most `limit.ui_shell_palette_query_chars_max` characters.

### type:ExpressionResult

- **Owner:** ASE

```rust
pub struct ExpressionResult {
    pub value: f64,       // NaN for text that is not an expression and for every domain error
    pub display: SmolStr, // the text shown, §3.1
}
```

### qry:ui.palette_expression — Evaluate a math expression of the palette

- **Satisfies:** REQ-ASE-938
- **Gating:** REQ-ASE-938
- **Limits:** none
- **Parameters:** `{ text: String }`, the query without its leading `=`, at most `limit.ui_shell_palette_query_chars_max` characters as every palette query is.
- **Result:** `ExpressionResult`.
- **Errors:** none. A text that is not an expression has the value NaN, as pixel editor shows `NaN`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.expression_result(Text))` | `REQ-ASE-938` |

The query is pure and total: one row, no refusal. `ui.expression_result(Text)` is the value `ui.expression_value(Text)` of §3.1 with its display text `ui.expression_display(Value)`.

## 3. The expression language

### 3.1 Grammar and value

All arithmetic is IEEE 754 binary64 with round to nearest even, as the float rule of `traceability/mechanical-forms.md` §2 states. Whitespace between tokens is ignored.

```
expr    := term { ("+" | "-") term }
term    := power { ("*" | "/" | "%") power }
power   := unary [ "^" power ]                      right-associative
unary   := ("-" | "+") unary | primary
primary := number | constant | call | "(" expr ")"
call    := name "(" expr [ "," expr ] ")"
number  := digits [ "." digits ] [ ("e" | "E") [ "+" | "-" ] digits ]     such as 2.4e8
constant:= "pi" | "e"
```

- `%` is the remainder of the C operator `fmod` (the sign of the dividend), and `x ^ y` is `pow(x, y)`. A bare `e` is the constant; `e` after digits with an exponent is part of the number (`2.4e8`).
- Functions with one argument: `abs`, `acos`, `asin`, `atan`, `ceil`, `cos`, `cosh`, `exp`, `floor`, `ln`, `log`, `log10`, `sin`, `sinh`, `sqrt`, `tan`, `tanh`. With two arguments: `atan2(x, y)` and `pow(x, y)`. The names are case-sensitive. `ln` and `log` are both the natural logarithm and `log10` is base 10 (decision ADR-1216: the page lists all three names and gives no meaning to `log`; the natural logarithm is the meaning of `log` in the C and Lua libraries). `atan2(x, y)` takes its arguments in the order written, as the page lists it.
- The value of a text that does not match the grammar (an unclosed parenthesis, an unknown name, a wrong number of arguments, an empty text) is NaN. A function applied outside its domain gives NaN as the IEEE operation does; a division by zero gives an infinity.
- `display` is `NaN` for NaN, `inf` and `-inf` for the infinities, and otherwise the shortest decimal text that parses back to the same `f64` (plain notation when the decimal exponent is from -7 to 20, scientific notation otherwise).

### 3.2 What stays out

Variables, assignment, user functions and implicit multiplication are not part of the language. The evaluator reads no state and writes none, so a math row cannot change a document.

## 4. The script row (REQ-ASE-939)

A query whose first character is `@` is a script line in pixel editor: inline Lua whose global variables and functions persist until the application closes. Eidovra has a sandboxed scripting host (`scripting.md`, ADR-0011 as revisited by the owner decision of 2026-12-12 on the scripting engine: Lua 5.4 compiled to WebAssembly and hosted by a wasm runtime), and the script row uses it (owner decision of 2026-12-12 as recommended).

- A query that begins with `@` is never matched against commands (the `@` is the reserved prefix of the script row, as `=` is of the expression row); the palette shows exactly one row for it, the script row, whose text is the query after the `@`.
- Enter on the enabled script row issues `cmd:script.run` (`scripting.md`) with `source` `ScriptSource::Text { name: "run-command", text }` where `text` is the query after the `@` (at most `limit.script_source_bytes_max` bytes, else the row is disabled with `err:script.too_large`), empty `params` and `document` `None`. The line runs as one activation with the grants of the actor that typed it (REQ-ASE-1003: never more than the starter's authority), in the sandbox of the host with its fuel and memory limits (REQ-ASE-1001); one history entry per changed document, as for any run. The palette closes after the command is accepted and stays open when the run is refused.
- **Globals.** The run-command lines of one application session share one script session, so a global variable or function defined by one line is visible to every later line, until the application closes (the pixel editor's rule). Closing the application, or `cmd:script.abort` of that session, ends it; nothing is saved.
- **Output and errors.** Printed output and the error of a failed line show in the script output list of the scripting host (`scripting.md`, REQ-ASE-1002 codes), and the palette shows the error code in the script row's reason line; a failed line changes no document.
- The row is enabled only when the host is available for the actor (`security/`: the capability of running scripts). It is disabled, with the reason `err:ui.palette_script_unavailable`, when the host is unavailable on this build or the actor holds no grant to run scripts (for example a headless run without a grant on the command line, or an agent session without the user's explicit grant); Enter on a disabled row does nothing, as for any disabled row (`command-palette.md` §1).

## 5. Mouse Back and Forward as chord keys (REQ-ASE-940)

### 5.1 Chord grammar

The key names of `shortcuts/index.md` §1 gain two pointer keys: `MouseBack` (the X1 button, the one most mice use for Back) and `MouseForward` (the X2 button). A chord is `Mod`, `Shift` and `Alt` modifiers, if any, and one of these keys, in the canonical text `Mod+Shift+Alt+MouseBack`. They map to the `KeyCode` variants `MouseBack` and `MouseForward`, which `frontend/application-shell/types.md` §3 gains. Neither can take part in a `Space+..` combination (`Space` is not a modifier). These two spellings are the stored spelling: the keymap records of `shortcuts/index.md` §2.3 hold the canonical text, and `MouseBack` and `MouseForward` are the `KeyCode` names (decided by the owner 2026-12-12 as recommended; `Mouse4`, `Mouse5`, `MouseX1` and `MouseX2` are never written and are refused by parsing with `err:keymap.unsupported_key`).
the pixel editor's Mouse Wheel and middle-button bindings are not added by this requirement: the middle button is a navigation gesture of `frontend/interactions/input-mapping.md` §3.2.

### 5.2 Binding and resolution

- A pointer-key chord is bound with `cmd:prefs.keymap_bind` in any context of `shortcuts/index.md` §2.2, to any command, including `cmd:tool.select` (a tool) and, as `Hold:<chord>`, to a Drag Value (`REQ-ASE-808`) or to `cmd:tool.simulate_button` (§6). No default row uses one (pixel editor binds none), so §5 of `shortcuts/index.md` gains no row; the conflict rules (`err:prefs.chord_conflict`, one command per chord and context) apply unchanged.
- A press (`PointerAuxEvent` with phase `Down`) over a surface resolves in the order of `shortcuts/index.md` §2.2, with the surface's context, and the first match runs and consumes the event. A focused text field does not consume a pointer-key chord (text keys do not apply). A modal dialog does: the chord resolves as for a key.
- A release (`Up`) ends a `Hold:` binding and does nothing for any other binding. A chord with no binding does nothing, and the event is still consumed so that the host never navigates the browser history.
- The modifiers of the chord are those held at the press, read as every pointer modifier is (`frontend/interactions/input-mapping.md` §1).

### 5.3 The platform event

The event is `PointerAuxEvent` (`AuxButton` is `Back` or `Forward`, the phase is `Down` or `Up`, with a position and a host time), defined once in `platforms/types.md` §5.

It is produced by the native host from the winit `MouseInput` buttons `Back` and `Forward` and by the browser host from the DOM pointer events whose `button` is 3 (Back) or 4 (Forward); both hosts call `preventDefault` on the `pointerdown`, `pointerup`, `mousedown`, `mouseup` and `auxclick` events of those buttons, so the page does not navigate. A host that cannot prevent the default action (the capability `CAP-PLAT-POINTER-AUX`) reports it `Degraded`, and the keymap editor then shows the two keys with that note; the bindings still work where the host delivers the event. A non-finite `pos` drops the event as for a `PointerSample`.

## 6. A key that simulates a mouse button (REQ-ASE-941)

the pixel editor's action modifiers "Trigger Left Mouse Button" and "Trigger Right Mouse Button" make a key act as that mouse button in the sprite editor. Eidovra binds them as hold chords of the Canvas context.

#### type:SimulatedButton

- **Owner:** ASE

```rust
pub enum SimulatedButton { Primary, Secondary }   // the left and the right mouse button
```

### cmd:tool.simulate_button — Press or release the simulated mouse button

- **Satisfies:** REQ-ASE-941
- **Gating:** REQ-ASE-941
- **Effects:** none
- **Limits:** none
- **Payload:** `SimulateButton { button: SimulatedButton, down: bool }`.
- **Result:** `Option<SimulatedButton>`, the value of `SessionState.simulated_button` after the command.
- **Errors:** err:tool.simulated_button_held, err:tool.simulated_button_not_held
- **Undo:** NoEntry (session state, part D §4.1; the gesture it starts creates its own history entry as a real pointer gesture does).
- **Surfaces:** a `Hold:<chord>` binding of the Canvas context in the keymap (press issues `down: true`, release issues `down: false`); no default chord (pixel editor declares the two actions with no key, `shortcuts/index.md` §5 gains the two unbound rows); MCP tool `tool_simulate_button`; CLI `eidovra tool simulate-button`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Down == true and tool.simulated_other_held(State, Button)` | `err:tool.simulated_button_held` | `REQ-ASE-941` |
| 2 | `Down == false and (\+ tool.simulated_is(State, Button))` | `err:tool.simulated_button_not_held` | `REQ-ASE-941` |
| 3 | `true` | `ok(tool.simulated_state(State, Button, Down), tool.simulated_value(Button, Down), [])` | `REQ-ASE-941` |

`tool.simulated_other_held(State, Button)` holds when `SessionState.simulated_button` is `Some` of the other button, `tool.simulated_is(State, Button)` when it is `Some(Button)`. A `down: true` for the button already held changes nothing and succeeds (the key repeat of a held key). `tool.simulated_value(Button, Down)` is `Some(Button)` for `Down` and `None()` otherwise.

**Gesture rule (decision ADR-1216).** While `simulated_button` is `Some(b)`, the input mapper of `frontend/interactions/input-mapping.md` treats the pointer, wherever it is over a viewport, as pressed with the button `b`:

1. When the value becomes `Some(b)` with the pointer over a viewport, the mapper delivers a press of `UiButton::Primary` for `Primary` and `UiButton::Secondary` for `Secondary` at the pointer position, with the modifiers held, `pan_held` false, source `NoPressure` and pressure 1.0, as a mouse press does (`platforms/browser-host.md` §8.2). With the pointer outside every viewport the press waits for the pointer to enter one and is delivered at that position.
2. Pointer moves while it holds are the moves of that drag. When the value becomes `None` the mapper delivers the release at the pointer position, so the gesture ends as a real release ends it. A stroke or a drag that this starts is the stroke or the drag the real button would start, with the same command, the same history entry and the same refusals.
3. A real press that is already down wins: while a real button is down, a press of the simulated button is ignored, and the simulated release is ignored when its press was. Losing window focus issues `down: false` for the held button, as for every hold chord (`shortcuts/index.md` §3.2).
4. The value is session state, never saved and never part of a document.

## 7. Requirements

### REQ-ASE-938 — The Run Command window

- **Statement:** The command palette opens with `Mod+Space` except on macOS, lists a command once per argument row of the keymap as well as once per command, evaluates a query that starts with `=` as the expression language of §3 by a pure query, and runs no command from the expression row.
- **Priority:** should

#### AC-ASE-938.1 — Expression value

- **Criterion:** For each of the 17 one-argument functions and the two two-argument functions, on 200 generated arguments each, and for 1,000 generated expressions of the grammar of §3.1 with random operators, parentheses, constants and numbers, `qry:ui.palette_expression` returns the value of a reference evaluator that uses the IEEE 754 operations and `fmod` with round to nearest even, bit for bit (NaN equal to NaN), and `display` is the text that §3.1 states. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, ui.expression_case,
        holds(f64.bits(value(qry:ui.palette_expression(text(E)))) == f64.bits(ui.reference_value(text(E)))
              and display(qry:ui.palette_expression(text(E))) == ui.reference_display(ui.reference_value(text(E))))).
evidence := sampled(gen.ExpressionCase, 1000).
```

#### AC-ASE-938.2 — Invalid text

- **Criterion:** A text with an unclosed parenthesis, an unknown name, a wrong argument count, a trailing operator and the empty text each return NaN with display `NaN`; `1/0` returns `inf` and `-1/0` returns `-inf`; `2.4e8` is 240000000 and `2 ^ 3 ^ 2` is 512. 7 of 7 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(display(qry:ui.palette_expression("(1+2")) == "NaN"
              and display(qry:ui.palette_expression("foo(1)")) == "NaN"
              and display(qry:ui.palette_expression("atan2(1)")) == "NaN"
              and display(qry:ui.palette_expression("1+")) == "NaN"
              and display(qry:ui.palette_expression("")) == "NaN"
              and display(qry:ui.palette_expression("1/0")) == "inf"
              and display(qry:ui.palette_expression("-1/0")) == "-inf"
              and value(qry:ui.palette_expression("2.4e8")) == 240000000.0
              and value(qry:ui.palette_expression("2 ^ 3 ^ 2")) == 512.0).
evidence := concrete.
```

#### AC-ASE-938.3 — Chord and argument variants

- **Criterion:** On the Windows, Linux and web profiles `Mod+Space` opens the palette in the same state as `Mod+Shift+A` and with a modal open returns `err:ui.palette_blocked_by_modal`; on the macOS profile the row is dropped and the load reports it; for every row of `shortcuts/index.md` §5 with non-empty arguments the palette contains one entry for the command with those arguments, and running it submits the command's envelope with those arguments and no parameter form; no entry is listed twice. 100 of 100 runs per profile.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profiles("windows", "linux", "web", "macos"), keymap_default_table("shortcuts/index.md section 5"), registry(all_commands)].
do := [key("Mod+Space"), key("Mod+Shift+A"), type("zoom"), run_selected("argument variant")].
expect := [palette_state_after_mod_space_equals_palette_state_after_mod_shift_a == true, macos_row_dropped_and_reported == true, one_entry_per_argument_row == true, argument_variant_envelope_has_no_parameter_form == true, duplicate_entries == 0].
```

#### AC-ASE-938.4 — The expression row runs nothing

- **Criterion:** For 200 generated queries that begin with `=`, the palette lists the expression row with the text of `qry:ui.palette_expression`, Enter on the expression row issues no envelope and leaves the palette open, and the command results are those of the whole query. Zero exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "queries beginning with =")].
do := [type(query), key("Enter")].
expect := [expression_row_text_equals_query_result == true, envelopes_sent == 0, palette_open_after_enter == true, command_results_equal_results_of_whole_query == true].
```

### REQ-ASE-939 — The script row of the Run Command window

- **Statement:** A query that begins with `@` is never matched against commands and shows exactly one script row; Enter on the enabled row runs the text after the `@` as one `cmd:script.run` activation with the grants of the typing actor and the globals of the shared run-command script session; the row is disabled with the reason `err:ui.palette_script_unavailable` when the host is unavailable or the actor holds no grant to run scripts.
- **Priority:** should

#### AC-ASE-939.1 — The reserved prefix and the disabled row

- **Criterion:** For 100 generated queries that begin with `@`, the palette lists exactly one row, the script row, and no command row; with the host unavailable or the actor without the grant to run scripts the row is disabled with the reason `err:ui.palette_script_unavailable` and Enter issues no envelope. Zero exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "queries beginning with @"), scripting_host(unavailable)].
do := [type(query), key("Enter")].
expect := [rows_listed == 1, script_row_enabled == false, script_row_reason == "err:ui.palette_script_unavailable", command_rows_listed == 0, envelopes_sent == 0].
```

#### AC-ASE-939.2 — The enabled row runs the line

- **Criterion:** With the host available and the actor granted, typing `@x = 5` and Enter issues exactly one envelope, `cmd:script.run` with source text `x = 5`, empty params and document `None`, under the actor's grants; typing `@app.alert(x)` afterwards runs in the same script session and reads `x` as 5; a line that raises leaves every document unchanged and shows its error code in the reason line; a line that the actor's grants do not allow to run commands is refused with `err:script.permission_denied` and changes nothing. 100 of 100 generated lines.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "lines beginning with @"), scripting_host(available), actor_grants(run_scripts)].
do := [type(query), key("Enter")].
expect := [envelopes_sent == 1, envelope_command == "cmd:script.run", source_text_equals_query_after_at == true, params_empty == true, globals_visible_to_next_line == true, failed_line_changes_documents == false].
```

### REQ-ASE-940 — Mouse Back and Forward as chord keys

- **Statement:** `MouseBack` and `MouseForward` are chord keys of the keymap grammar that bind to any command, tool or Drag Value in any context, fire on press, end a Hold binding on release, are consumed by the application so that a browser does not navigate, and have no default row.
- **Priority:** should

#### AC-ASE-940.1 — Grammar and storage

- **Criterion:** For the 2 pointer keys and the 8 subsets of the modifiers `Mod`, `Shift` and `Alt`, the canonical text parses and prints back to itself (`Mod+Shift+Alt+MouseBack`), a chord with `Space+` is refused with `err:keymap.unsupported_key`, the stored keymap record sorts by the canonical text and round trips, and the default table of `shortcuts/index.md` §5 holds no pointer-key row. 16 of 16 chords.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, pointer_key, all(M, modifier_subset,
        holds(chord.canonical_text(chord.parse(chord.text(M, K))) == chord.text(M, K)))).
evidence := exhaustive.
```

#### AC-ASE-940.2 — Press, release and navigation

- **Criterion:** In each of the contexts Global, Canvas and Timeline and for each pointer key, a press runs the bound command exactly once, a press with no binding runs nothing, a `Hold:` binding starts at the press and ends at the release, a focused text field does not consume the press, and the web host cancels the default action of the five DOM events of §5.3 so that the page does not navigate. 100 of 100 runs per key and context.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [contexts("Global", "Canvas", "Timeline"), pointer_keys("MouseBack", "MouseForward"), bindings("command", "Hold"), host("web", "native")].
do := [press_aux_button(key), release_aux_button(key)].
expect := [bound_command_runs_per_press == 1, unbound_press_runs_nothing == true, hold_starts_at_press_and_ends_at_release == true, text_field_does_not_consume == true, web_default_action_cancelled_for_five_events == true].
```

### REQ-ASE-941 — A key that simulates a mouse button

- **Statement:** `cmd:tool.simulate_button`, issued by a `Hold:<chord>` binding of the Canvas context, makes the pointer act as pressed with the primary or the secondary button for as long as the chord is held, with the gesture rule of §6, and its refusals are those of the decision table.
- **Priority:** should

#### AC-ASE-941.1 — Same gesture as the real button

- **Criterion:** For each of the 2 buttons and the 8 drawing tools, a drag of 100 generated pointer paths while the simulated button is held produces the same command stream, the same history entry and the same pixels as the same paths with the real button held, and the release of the chord ends the stroke. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [buttons("Primary", "Secondary"), tools("pencil", "eraser", "line", "rectangle", "ellipse", "fill", "spray", "eyedropper"), generated(100, "pointer paths")].
do := [cmd("cmd:tool.simulate_button"), drag(path), cmd("cmd:tool.simulate_button")].
expect := [command_stream_equals_real_button_stream == true, history_entry_equals_real_button_entry == true, pixels_equal_real_button_pixels == true, stroke_ended_at_release == true].
```

#### AC-ASE-941.2 — State rules

- **Criterion:** Pressing the other button while one is held returns `err:tool.simulated_button_held`; releasing a button that is not held returns `err:tool.simulated_button_not_held`; pressing the held button again succeeds and changes nothing; releasing returns `None`; losing window focus releases the held button; a press while a real button is down is ignored. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state, all(B, simulated_button,
        (holds(tool.simulated_other_held(S, B)) => holds(cmd:tool.simulate_button(S, B, true) == Err("tool.simulated_button_held")))
        & (holds(\+ tool.simulated_is(S, B)) => holds(cmd:tool.simulate_button(S, B, false) == Err("tool.simulated_button_not_held")))
        & (holds(tool.simulated_is(S, B)) => holds(case(cmd:tool.simulate_button(S, B, false), [ Ok(R) => R == None(), _ => false ]))))).
evidence := sampled(gen.SimulatedSession, 100).
```

## 8. Tests

### TEST-ASE-938 — Verification of the Run Command window

- **Verifies:** AC-ASE-938.1, AC-ASE-938.2, AC-ASE-938.3, AC-ASE-938.4
- **Method:** property test of the expression query against a reference evaluator, a table unit test of the fixed texts, and ui-interaction tests of the chord, the variants and the expression row.

### TEST-ASE-939 — Verification of the script row

- **Verifies:** AC-ASE-939.1, AC-ASE-939.2
- **Method:** ui-interaction test of the reserved prefix with no scripting host, and of the enabled row with a host and a granted actor.

### TEST-ASE-940 — Verification of the pointer-key chords

- **Verifies:** AC-ASE-940.1, AC-ASE-940.2
- **Method:** exhaustive test of the grammar, and ui-interaction tests of the press, the release and the web default action from recorded DOM streams.

### TEST-ASE-941 — Verification of the simulated button

- **Verifies:** AC-ASE-941.1, AC-ASE-941.2
- **Method:** integration test against the real-button gesture for each tool, and a table unit test of the state rules.

## 9. Errors and other tables

| Code | Meaning | Returned by |
|---|---|---|
| `err:tool.simulated_button_held` | A different simulated button is already held. | `cmd:tool.simulate_button` |
| `err:tool.simulated_button_not_held` | The simulated button to release is not the held one. | `cmd:tool.simulate_button` |
| `err:ui.palette_script_unavailable` | The script row is disabled because the scripting host is unavailable on this build or the actor holds no grant to run scripts. | the script row of the palette (reason text, no command) |

`SessionState` gains `simulated_button: Option<SimulatedButton>` (default `None`, never saved). The default table of `shortcuts/index.md` §5 gains the rows `cmd:tool.simulate_button` with `button=primary` and with `button=secondary`, both context Hold and unbound; the chord grammar of §1 of that file gains the keys of §5.1; `cmd:ui.palette_open` gains `Mod+Space` in `command-palette.md` §5.
