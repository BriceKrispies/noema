# Command palette

Owner: UI. Requirements `REQ-UI-060` to `REQ-UI-065`. Decision: ADR-0971 (search algorithm), ADR-0957 (focus and Escape).
Commands: `cmd:ui.palette_open`, `cmd:ui.palette_close`; query `qry:ui.palette_search` (commands-queries.md).

The palette runs any canonical command. It is a search over the command registry, not a second command surface: every entry
is a `CommandRef` of the registry, and executing one submits that command's ordinary envelope. The palette dispatches commands only.
It creates no `Effect`: effects are created by the owning command's transition (contracts §5), never by the palette.

## 1. State machine

```
Closed --cmd:ui.palette_open (no modal open)--> Open(query "", selected 0)
Open --typing (UiTransient query changes)--> Open(query changed, selected reset to first enabled hit)
Open --ArrowUp/ArrowDown/PageUp/PageDown--> Open(selected moved, clamped)
Open --Enter or click on enabled hit c--> Closed, with cmd:ui.palette_close{ran: c}, then c's envelope (or ParameterForm)
Open --Enter or click on disabled hit--> Open (no change; the hint shows disabled_reason)
Open --Escape or click outside--> Closed, cmd:ui.palette_close{ran: None}
Open --cmd:ui.palette_open again--> Open (idempotent; focus returns to the field)
Open --modal opened by another path--> Closed by the modal rule (ADR-0957), no palette_close command is needed (state change is in UiState.palette = None when modal opens)
```

- The palette cannot open while a modal is open: `cmd:ui.palette_open` returns `err:ui.palette_blocked_by_modal`.
- `UiState::palette` is `Some(PaletteState)` exactly in state `Open`. The query text is boundary state (`UiTransient`, ADR-0956); it
  is not in `AppState`. Agents reach the same results through `qry:ui.palette_search`, answered by the same `palette_search` function of `eidovra-core`'s `ui_queries` module that `view_palette` calls (view-models.md §1, ADR-0022).
- The palette has focus region `FocusRegion::Palette` (focus-and-keyboard.md §2) while open, and returns focus to the previous region on close.

## 2. Matching

All arithmetic is integer. Inputs: `query` (UTF-8), a candidate `title`, `identifier` (the `CommandRef` text with `.` and `_` as separators), and
`menu_path` (possibly absent, like `Layer > New layer`).

### 2.1 Normalisation

`norm(s)`: each `char` is lowercased (Unicode simple case mapping of the first produced char). A character is a **separator** when it
is not alphanumeric (`char::is_alphanumeric` is false). Separators are never matched by query tokens, but they define word starts.

### 2.2 Tokens

`tokens(query)`: `norm(query)` split on runs of separators, dropping empty parts; keep at most `PALETTE_TOKENS_MAX = 8` tokens, each at most 32
characters (longer tokens are cut). An empty token list is the empty query (§4.1).

### 2.3 Per-field token score

For a token `t` (a sequence of characters) and a normalised text `s`:

1. Greedy leftmost subsequence: for `k = 0 .. len(t)`, find the smallest index `j_k > j_{k-1}` (with `j_{-1} = -1`) with `s[j_k] == t[k]`. If none exists, the field score is absent (no match).
2. For each matched index `j_k`:
   - `+16` base;
   - `+24` if `j_k == 0` or `s[j_k - 1]` is a separator (word start);
   - `+16` if `k > 0` and `j_k == j_{k-1} + 1` (consecutive);
   - `−min(gap, 3)` if `k > 0`, with `gap = j_k − j_{k-1} − 1`.
3. `+64` if `s` starts with `t` (prefix), and a further `+64` if `s == t` (exact).
4. The raw score `r` is the sum of 1 to 3. The field score is `r × w / 100` with integer division, where `w` is the field weight:
   title `w = 100`, identifier `w = 60`, menu path `w = 50`.

### 2.4 Entry score

For each token, the token's score is the maximum of its field scores over the three fields (absent if no field matches). An entry **matches**
when every token matches. Its score is the sum of its token scores.

### 2.5 Worked example

Query `nl`, title `New layer`, no other fields matching:
- `n` at `j = 0`: base 16, word start 24, no gap: 40.
- `l` at `j = 4` (preceded by a space): base 16, word start 24, `k = 1`, gap `4 − 0 − 1 = 3`, penalty `−3`: 37.
- Sum 77; the text does not start with `nl`, so no prefix bonus. Title field score is `77 × 100 / 100 = 77`.

## 3. Ranking

For a non-empty query, the sort key of a matching entry is, in order (ADR-0971):

1. `disabled` (false first);
2. entry score descending (the sum of §2.4, without recency);
3. recency descending, where `recency = max(0, 12 − k)` for the entry at index `k` of the MRU list `UiState::recent_commands`
   (`k = 0` is most recent; absent: 0);
4. the title's UTF-8 bytes ascending;
5. the identifier ascending.

For an empty query the list is the MRU list in order (up to 16 entries, enabled or not), followed by all other entries in registry order
(which is menu order for menu commands, then the remaining commands alphabetically by identifier).

The list is truncated to `PALETTE_RESULTS_MAX = 200`; `total_matches` counts before truncation.

## 4. Entries

### 4.1 Source

`PaletteEntryView` (types.md §6) for every command of the registry. `title` is the menu row label if the command has one, else the registry title.
`menu_path` is present for commands that appear in a menu row. `shortcut` is the chord of the active profile, if the menu row has one.
`enabled` is the value of one predicate evaluation path for menus and palette (menus-predicates.md §2, ADR-0985): the row's Enabled predicate
evaluated on the current `MenuContext`. A command with no menu row is enabled by `ui:predicate.always`, the predicate `true` of that table.
A command whose owner declares an availability condition has it read by the owner's query; the palette then shows that query's result as
`enabled` and its refusal as `disabled_reason`. No other source of `enabled` exists.

### 4.2 Display

- Width `PALETTE_WIDTH = 560` points, centred horizontally in the workspace, top at 15 % of the workspace height.
- Field at the top, 32 points, showing the query and a `Commands` placeholder when empty.
- Results: up to `PALETTE_VISIBLE_ROWS = 12` rows of 28 points, scrolling to the selection.
- Row: title (matched characters emphasised by the DS emphasis token), menu path in the secondary text token, shortcut right-aligned
  in the monospace token, disabled rows drawn with the disabled token and the `disabled_reason` as a suffix.
- Footer: `<total_matches> results` or, with no results, `No commands match “<query>”.`
- The initial selection is the first enabled row. Typing re-selects the first enabled row.

## 5. Keys

| Key | Action |
|---|---|
| Typing | edits the query (`Mod` chords other than clipboard are not consumed by the field) |
| `ArrowDown`, `ArrowUp` | move selection by one, clamped (no wrap) |
| `PageDown`, `PageUp` | move by 12, clamped |
| `Home`, `End` | first and last row (with the field empty) |
| `Enter` | run the selected row (§6) |
| `Escape` | close |
| `Tab` | no effect (focus stays in the field) |

The palette's default chord is `Mod+Shift+A` native and `Mod+Alt+Shift+A` browser (menus-predicates.md §4). Opening with the chord while open
is idempotent. A second default chord, `Mod+Space` (the pixel editor's Run Command chord, not bound on macOS), opens it in the same way.
The palette also lists one entry per keymap row that carries arguments, and a query that starts with `=` shows a math row (`qry:ui.palette_expression`); a query that starts with `@` shows the script row (a disabled row until the scripting question is answered). These three additions are specified in `editor/pixel-editor/parity-gaps/input-run-command.md` §2 to §4 (REQ-ASE-938, REQ-ASE-939).

## 6. Execution

1. Build the command value for the selected entry from its `CommandRef`. If the registry marks the command as requiring arguments, go to step 4.
2. Submit `cmd:ui.palette_close { ran: Some(ref) }` (updates `recent_commands`, sets `palette = None`), then submit the command's envelope
   with no payload (`{}`) and the ActorId `user`.
3. If the command returns an error, the error is posted as a notification `Error` with the command's message; the palette stays closed.
4. A command requiring arguments opens `ModalKind::ParameterForm { command }` through `cmd:ui.modal_open` after the palette closes. The form
   is generated from the command's payload schema (components/, which defines the form controls; the shell defines only the modal).
   Submitting the form issues the command with the entered payload.

An entry never executes more than one command. A palette entry that names `cmd:ui.palette_open` is refused as a no-op (the palette is already open).

## 7. Requirements

### REQ-UI-060 — Palette opens and closes as §1 states

- **Statement:** The palette moves between Closed and Open exactly by the transitions of §1, is refused while a modal is open, and its open state is `UiState::palette`.
- **Priority:** must

#### AC-UI-060.1 — Transition table

- **Criterion:** Every (state, input) row of §1 yields the listed state and effect, with 0 exceptions over the transition table of 8 rows.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ui.palette_transition_row, holds(ui.palette_transition(row_state(R), row_input(R)) == row_outcome(R))).
evidence := exhaustive.
```

#### AC-UI-060.2 — Blocked by modal

- **Criterion:** With any of the 12 `ModalKind` values open, `cmd:ui.palette_open` returns `err:ui.palette_blocked_by_modal` and leaves the state unchanged, in 12 of 12 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, modal_kind, holds(cmd:ui.palette_open(ui.state_with_modal(K), "") == Err("ui.palette_blocked_by_modal")) & holds(ui.state_after_palette_open(ui.state_with_modal(K)) == ui.state_with_modal(K))).
evidence := exhaustive.
```

### REQ-UI-061 — Matching is the specified integer algorithm

- **Statement:** The matching of §2 is exactly the function specified there, so that every platform and MCP return the same matches and scores.
- **Priority:** must

#### AC-UI-061.1 — Worked example and corpus

- **Criterion:** The score of `nl` against `New layer` is 77, and against a corpus of 5000 (query, title) pairs generated from the registry, the implementation's scores equal a reference implementation of §2 in 100 % of pairs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(ui.palette_match_score("nl", "New layer", "", None()) == 77) & all(P, query_title_pair, holds(ui.palette_match_score(query(P), title(P), "", None()) == ui.section2_match_score(query(P), title(P), "", None()))).
evidence := [concrete, sampled(gen.QueryTitlePair, 5000)].
```

### REQ-UI-062 — Ranking and recency

- **Statement:** Results are ordered by the key of §3, and the empty query lists recent commands first.
- **Priority:** must

#### AC-UI-062.1 — Sort key

- **Criterion:** For 2000 random result sets, the output is sorted by the five-part key of §3 with 0 violations, and disabled entries never precede enabled ones.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ui.palette_result_set, holds(ui.palette_output(R) == array.sort(ui.palette_output(R), ui.palette_key_before) and array.all(array.take(ui.palette_output(R), array.count(ui.palette_output(R), E => \+ ui.entry_disabled(E))), E => \+ ui.entry_disabled(E)))).
evidence := sampled(gen.PaletteResultSet, 2000).
```

#### AC-UI-062.3 — Fixed tie-break corpus

- **Criterion:** For the corpus of four entries (title, identifier, enabled, MRU index): `Ab`, `z.one`, enabled, none; `Ab`, `a.two`, enabled, none;
  `AB`, `m.three`, disabled, none; `Abc`, `q.four`, enabled, 0; and the query `ab`, the result order is `Ab` (`a.two`), `Ab` (`z.one`), `Abc`
  (`q.four`), `AB` (`m.three`). The scores are 200, 200, 136 and 200 (the disabled entry ranks last), with 0 differences from this order.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.palette_results([ui.palette_entry("Ab", "z.one", true, None()), ui.palette_entry("Ab", "a.two", true, None()), ui.palette_entry("AB", "m.three", false, None()), ui.palette_entry("Abc", "q.four", true, Some(0))], "ab") == [ui.palette_entry("Ab", "a.two", true, None()), ui.palette_entry("Ab", "z.one", true, None()), ui.palette_entry("Abc", "q.four", true, Some(0)), ui.palette_entry("AB", "m.three", false, None())] and ui.palette_scores([ui.palette_entry("Ab", "z.one", true, None()), ui.palette_entry("Ab", "a.two", true, None()), ui.palette_entry("AB", "m.three", false, None()), ui.palette_entry("Abc", "q.four", true, Some(0))], "ab") == [200, 200, 136, 200]).
evidence := concrete.
```

#### AC-UI-062.2 — Empty query order

- **Criterion:** With 16 recent commands, the empty query lists them first in MRU order, then all other entries in registry order, in 100 % of 100 random MRU lists.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, recent_commands, holds(array.len(M) == 16) => holds(ui.empty_query_results(M) == array.concat(M, ui.registry_order_without(M)))).
evidence := sampled(gen.RecentCommands, 100).
```

### REQ-UI-063 — Display shows shortcuts, paths and disabled reasons

- **Statement:** Each row shows the title, the menu path when present, the active shortcut when present, and the disabled reason for disabled entries, with the layout of §4.2.
- **Priority:** must

#### AC-UI-063.1 — Row content

- **Criterion:** For every entry of the registry in the native profile, the row text equals title, menu path, shortcut and reason as the entry specifies, with 0 differences in a golden set of 40 rows at 2 font scales.
- **Verification:** golden-image
- **Class:** exact
- **Test:** ? The golden check needs two things the criterion does not name: which 40 rows of the native-profile registry form the golden set (all entries, or a chosen 40), and which two font scales are used. Both values are needed in the given and golden keys.

### REQ-UI-064 — The palette runs any canonical command

- **Statement:** Every registry command can be chosen in the palette; commands needing arguments open a parameter form instead of running with missing data.
- **Priority:** must

#### AC-UI-064.1 — Every command reachable

- **Criterion:** For every command of the registry, a palette search for its identifier returns it as a result, and running it produces the same envelope as the corresponding menu or MCP call (or the parameter form when it needs arguments), for 100 % of commands.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [registry(all_commands), palette_open(seed_query(""))].
do := [search_by_identifier(command), run_selected(command), for_each(command_of_registry)].
expect := [every_command_found_as_result == true, every_envelope_equals_menu_or_mcp_or_parameter_form == true].
```

### REQ-UI-065 — Palette latency

- **Statement:** A search over the full registry of 1500 entries completes within the frame budget.
- **Priority:** should

#### AC-UI-065.1 — Search time

- **Criterion:** On the reference native host, the p95 of `qry:ui.palette_search` over 500 queries of 1 to 8 tokens against 1500 entries is at most 2.0 ms, and the p99 is at most 4.0 ms.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-UI-PALETTE-SEARCH".
hardware := "HW-A".
percentile := [95, 99].
threshold := [perf.bound_at("HW-A", 95, 2.0), perf.bound_at("HW-A", 99, 4.0)].
```
