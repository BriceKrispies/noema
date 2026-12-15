# Shell commands, queries and errors

Owner: UI. Requirements `REQ-UI-100` and `REQ-UI-101` are defined here. Every command issues one `CommandEnvelope` (ARCH) and is
executed by the core; the shell owns only the commands in the `ui`, `workspace`, `panel` and `prefs` namespaces. Document, project,
history and viewport commands used by the shell are owned by their areas and are listed in [_interfaces.md](_interfaces.md) §1.

Source of names: this file is the only source of command, query and error identifiers of the shell. Floating a panel, docking it
and moving it between groups are one command, `cmd:workspace.dock_move` (a `Floating` or group target), and focusing a panel is
`cmd:ui.focus_set` with `FocusRegion::Panel`; the shell defines no float, dock or focus command for panels
(rulings-r1 R8 and DEF-UI-R1-650). Built-in presets are constants (ADR-0973): no command writes or deletes a built-in preset, and
`cmd:workspace.save_preset` creates user presets only. Payload and result field names and types are those
of [types.md](types.md) and are not restated here; a field missing from `types.md` is a deficiency of `types.md`.

## REQ-UI-100 — Shell commands are the only shell write path

- **Statement:** Every change to `UiState` that persists, is observable through MCP, or is undoable is one of the commands of §1 to §3, and the
  commands are the only path by which the shell writes state. Every gesture, the dock, tab and splitter gestures of the panels and the viewport gestures, is `UiState.interaction` and commits exactly one command on release (ADR-0956 as superseded by rulings-r1 R11.1 and ADR-0070; types.md §1).
- **Priority:** must

### AC-UI-100.1 — Registry coverage

- **Criterion:** Every `cmd:ui.*`, `cmd:workspace.*`, `cmd:panel.*` and `cmd:prefs.*` identifier in this file is a registry entry with an MCP
  tool and a CLI form, in 100 % of the 31 commands of §1 to §4, with 0 entries missing.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_identifiers(file("commands-queries.md"), [ui, workspace, panel, prefs]), commands_in_sections(1, 4, 31)].
do := [registry_entry(command), mcp_tool(command), cli_form(command)].
expect := [registry_entries_missing == 0, commands_counted == 31, mcp_tool_present == true, cli_form_present == true].
```

### AC-UI-100.2 — Refusals leave state unchanged

- **Criterion:** For each command of §1 to §3 and each error it lists, submitting an input that triggers the error leaves `UiState` and
  `Preferences` byte-identical, in 100 % of the cases in the property corpus of testing.md.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The property corpus is named as "the property corpus of testing.md", but testing.md defines no such corpus (its corpora are the palette and split corpora of TEST-UI-033, TEST-UI-032 and TEST-UI-125). The statement quantifies over each command of sections 1 to 3 and each error it lists, and the evidence needs the corpus generator and its case count. Which corpus, and how many cases, is meant?

## REQ-UI-101 — Preference writes are validated and versioned

- **Statement:** Every `cmd:prefs.*` write validates its payload against `Preferences` before storage, and the stored file carries the
  schema version of types.md §4.
- **Priority:** must

### AC-UI-101.1 — Validation before storage

- **Criterion:** For 200 generated payloads of `PreferenceChange` (including `Density` of both values), of which 50 are out of range, the stored preferences change only for the 150
  valid payloads, with the 50 invalid ones returning their listed error (`err:ui.scale_out_of_range` for a `UiScale` outside 75..=200 or off the step of 5, `err:prefs.value_out_of_range` for the others), in 100 % of cases; `Preferences::default()` has theme `Dark` and density `Compact`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ui.preference_change_case, (holds(\+ ui.preference_change_invalid(C)) => holds(cmd:prefs.set(state(C), change(C)) == Ok(ui.preference_set(state(C), change(C)))))
        & (holds(ui.preference_change_invalid(C)) => holds(cmd:prefs.set(state(C), change(C)) == Err(( ui.is_scale_change(change(C)) -> "ui.scale_out_of_range" ; "prefs.value_out_of_range" )))))
    & holds(theme(preferences.default()) == Dark() and density(preferences.default()) == Compact()).
evidence := [sampled(gen.PreferenceChangeCase(50), 200), concrete].
```

### AC-UI-101.2 — Version field present

- **Criterion:** Every file written by the preference store contains the field `schema` (types.md §2) equal to 1 (`LAYOUT_SCHEMA_VERSION`), in 100 % of 50 writes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [preference_writes(50)].
forward := [write_preferences(preferences)].
backward := [read_schema(written_file)].
expect := [schema_field(written_file) == 1].
samples := 50.
```

---

## 1. Commands in the `ui` namespace

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ui_shell_palette_query_chars_max` | `128` | characters | `REQ-UI-060` |
| `limit.ui_shell_modal_stack_max` | `4` | modals | `REQ-UI-070` |
| `limit.ui_shell_notification_message_bytes_max` | `512` | bytes | `REQ-UI-080` |
| `limit.ui_shell_notification_detail_bytes_max` | `2048` | bytes | `REQ-UI-080` |
| `limit.ui_shell_notification_action_chars_max` | `32` | characters | `REQ-UI-080` |
| `limit.ui_shell_notification_max` | `64` | notifications | `REQ-UI-080` |
| `limit.ui_shell_recent_max` | `16` | entries | `REQ-UI-101` |
| `limit.ui_shell_interface_scale_min` | `75` | percent | `REQ-UI-101` |
| `limit.ui_shell_interface_scale_max` | `200` | percent | `REQ-UI-101` |
| `limit.ui_shell_interface_scale_step` | `5` | percent | `REQ-UI-101` |
| `limit.ui_shell_split_ratio_min` | `50` | permille | `REQ-UI-032` |
| `limit.ui_shell_split_ratio_max` | `950` | permille | `REQ-UI-032` |
| `limit.ui_shell_dock_nodes_max` | `256` | nodes | `REQ-UI-031` |
| `limit.ui_shell_preset_name_scalars_max` | `40` | Unicode scalar values | `REQ-UI-055` |
| `limit.ui_shell_presets_per_workspace_max` | `8` | presets | `REQ-UI-055` |
| `limit.ui_shell_presets_total_max` | `32` | presets | `REQ-UI-055` |
| `limit.ui_shell_preset_record_bytes_max` | `16384` | bytes | `REQ-UI-054` |
| `limit.ui_shell_layout_schema_version` | `1` | none | `REQ-UI-054` |
| `limit.ui_shell_recent_display_name_bytes_max` | `128` | bytes | `REQ-UI-101` |

### type:UiCommand — Payload enum of the `ui` namespace

- **Owner:** UI

One variant per `cmd:ui.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum UiCommand {
    PaletteOpen { seed_query: String },
    PaletteClose { ran: Option<CommandRef> },
    ModalOpen { kind: ModalKind },
    ModalClose { modal: ModalId, outcome: ModalOutcome },
    NotifyPost { notification: Notification },
    NotifyDismiss { notification: NotificationId },
    FocusSet { region: FocusRegion, via: FocusVia },
    FullscreenSet { mode: FullscreenMode },
    RailOverlaySet { group: Option<NodeId> },
    OpenExternal { target: HelpTarget },
    ExportPickDestination { request_hash: ContentHash },
    ExportPickAnswer { request_id: u64, destination: SmolStr },
    ExportCancel,
    SamplerPause { paused: bool },
    Explain,                                                 // WG-6857, ADR-1553: `help.md` section 4
}
```

### cmd:ui.palette_open — Open the command palette

- **Satisfies:** REQ-UI-060, REQ-UI-064
- **Gating:** REQ-UI-060, REQ-UI-064, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_palette_query_chars_max
- **Payload:** `{ seed_query: String }` (may be empty; a value longer than 256 bytes is cut to its first 256 bytes, at a character boundary, before the rule below)
- **Result:** `UiState::palette` set to `Some(PaletteState)` (types.md §6); `seed_query` is truncated to `PALETTE_QUERY_MAX` characters
- **Errors:** `err:ui.palette_blocked_by_modal`
- **Undo:** none (transient UI state; not recorded in history)
- **Surfaces:** `ui:menu.window.palette`; shortcut `Mod+Shift+A` (browser `Mod+Alt+Shift+A`); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.blocks_palette(State)` | `err:ui.palette_blocked_by_modal` | `REQ-UI-060`, `AC-UI-060.2`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.palette_opened(State, str.prefix_chars(str.prefix_bytes(SeedQuery, 256), limit.ui_shell_palette_query_chars_max)), none(), [])` | `REQ-UI-060` |

`ui.blocks_palette(State)` is true when a modal of `modals(ui(State))` has `blocks_palette = true` (types.md §4). `ui.palette_opened(State, Query)` is `State` with `palette` set to `Some(PaletteState)` (types.md §6) whose query is `Query`. `str.prefix_chars(S, N)` is the first `N` Unicode scalar values of `S`, or `S` when it has fewer. `str.prefix_bytes(S, N)` is the longest prefix of `S` of at most `N` bytes that ends at a character boundary, so a seed of more than 256 bytes is cut before the character rule applies. `ui(State)` is the `ui` layer of the application state (contracts §3), and `modals`, `palette` and the other accessors of `UiState` are its fields (types.md §1).

`str.prefix_chars` is the definition of `std.str.prefix_chars` of Noema (the byte offset after the first `N` characters, then the slice up to it; `S` when it has fewer). `str.prefix_bytes` is stated here from its sentence: when `N` is at least the byte length of `S` it is `S`; otherwise it is the slice of `S` up to the largest byte offset `K` of at most `N` that begins a character, that is whose byte is not a UTF-8 continuation byte (`0x80..=0xBF`); offset `0` always begins one.

```noema str.prefix_bytes
def str.prefix_bytes :: str -> int -> str.
str.prefix_bytes(S, N) :=
    ( N >= str.byte_len(S) -> S ; str.slice(S, 0, str.char_start_at_or_before(S, N)) ).

def str.char_start_at_or_before :: str -> int -> int.
str.char_start_at_or_before(S, K) :=
    ( K =< 0 -> 0
    ; ( str.byte_at(S, K) >= 128 and str.byte_at(S, K) < 192 -> str.char_start_at_or_before(S, K - 1) ; K ) ).
```


```noema ui.cmd.palette_open
def ui.clock :: app_state -> timestamp.
ui.clock(State) := case(clock_seen(ui(State)), [ Some(T) => T, None() => Timestamp(0) ]).

def ui.blocks_palette :: app_state -> bool.
ui.blocks_palette(State) := array.len(modals(ui(State))) > 0.

def ui.palette_opened :: app_state -> str -> app_state.
ui.palette_opened(State, Query) :=
    app_state.with_ui(State, ui_state.with_palette(ui(State), Some(PaletteState(Query, ui.clock(State))))).
```

The time of the palette (`opened_at`), of a modal (`opened_at`) and of a notification (`created_at`, the base of `expires_at`) is `ui.clock(State)`: `UiState::clock_seen` when a `Tick` has been applied and `Timestamp(0)` before the first (ledger WG-6739, rows 1 and 2). `ui.blocks_palette(State)` is true when any modal is open: command-palette.md section 1 refuses the palette "while a modal is open" and AC-UI-060 tests it with every `ModalKind`, so the `blocks_palette = true` of the row is every modal's value (ledger WG-6739, row 3).

### cmd:ui.palette_close — Close the command palette

- **Satisfies:** REQ-UI-060
- **Gating:** REQ-UI-060, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ ran: Option<CommandRef> }` (set when the palette executed a command; the shell then submits that command as its own envelope)
- **Result:** `UiState::palette` set to `None`; the live query text is discarded (ADR-0956)
- **Errors:** none
- **Undo:** none
- **Surfaces:** `Escape` in the palette; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.palette_closed(State), none(), [])` | `REQ-UI-060` |

`ui.palette_closed(State)` is `State` with `palette` set to `None()`; the live query text is held by the boundary and is discarded with it. `Ran` is not read by the state change: the shell submits it as its own envelope.


```noema ui.cmd.palette_close
def ui.palette_closed :: app_state -> app_state.
ui.palette_closed(State) := app_state.with_ui(State, ui_state.with_palette(ui(State), None())).
```

### cmd:ui.modal_open — Open a modal dialog

- **Satisfies:** REQ-UI-070, REQ-UI-073
- **Gating:** REQ-UI-070, REQ-UI-073, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_modal_stack_max
- **Payload:** `{ kind: ModalKind }` (types.md §4)
- **Result:** the new `ModalState` pushed on the stack; `ModalId` is `next_modal_id`
- **Errors:** `err:ui.modal_stack_full`
- **Undo:** none
- **Surfaces:** Settings, Help, Window and Tools menu rows that open a modal (menus-tools-window-settings-help.md); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(modals(ui(State))) >= limit.ui_shell_modal_stack_max` | `err:ui.modal_stack_full` | `REQ-UI-070`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.modal_pushed(State, Kind), next_modal_id(ui(State)), [])` | `REQ-UI-070`, `REQ-UI-073` |

`ui.modal_pushed(State, Kind)` is `State` with a `ModalState` of kind `Kind` pushed on top of `modals(ui(State))` and `next_modal_id` advanced (types.md §1, strictly increasing); the Result is the id the new modal takes, which is `next_modal_id(ui(State))` before the advance. `array.len(L)` is the number of elements of `L`.


```noema ui.cmd.modal_open
def ui.modal_pushed :: app_state -> modal_kind -> app_state.
ui.modal_pushed(State, Kind) :=
    Pushed is ui_state.with_modals(ui(State), array.push(modals(ui(State)),
                  ModalState(ModalId(next_modal_id(ui(State))), Kind, ui.clock(State), focus(ui(State))))),
    app_state.with_ui(State, ui_state.with_palette(ui_state.with_next_modal_id(Pushed, next_modal_id(ui(State)) + 1), None())).
```

### cmd:ui.modal_close — Close a modal and report its outcome

- **Satisfies:** REQ-UI-072
- **Gating:** REQ-UI-072, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ modal: ModalId, outcome: ModalOutcome }`
- **Result:** the modal removed from the stack; the outcome is returned to the caller that opened it
- **Errors:** `err:ui.modal_not_open`
- **Undo:** none
- **Surfaces:** dialog buttons, `Escape` (outcome `Cancel`); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.modal_on_stack(State, Modal)` | `err:ui.modal_not_open` | `REQ-UI-072`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.modal_removed(State, Modal), Outcome, [])` | `REQ-UI-072` |

`ui.modal_on_stack(State, M)` is true when a `ModalState` with id `M` is in `modals(ui(State))`. `ui.modal_removed(State, M)` is `State` with that modal removed from the stack; the Result is the `Outcome` the caller receives.


```noema ui.cmd.modal_close
def ui.modal_pos :: array(modal_state) -> modal_id -> int -> int.
ui.modal_pos(Ms, M, I) :=
    ( I >= array.len(Ms) -> I
    ; id(array.at(Ms, I)) == M -> I
    ; ui.modal_pos(Ms, M, I + 1) ).

def ui.modal_on_stack :: app_state -> modal_id -> bool.
ui.modal_on_stack(State, M) := ui.modal_pos(modals(ui(State)), M, 0) < array.len(modals(ui(State))).

def ui.modal_removed :: app_state -> modal_id -> app_state.
ui.modal_removed(State, M) :=
    P is ui.modal_pos(modals(ui(State)), M, 0),
    app_state.with_ui(State, ui_state.with_modals(ui(State),
        array.tabulate(array.len(modals(ui(State))) - 1, J, array.at(modals(ui(State)), ( J < P -> J ; J + 1 ))))).
```

### cmd:ui.notify_post — Post a notification

- **Satisfies:** REQ-UI-080, REQ-UI-081
- **Gating:** REQ-UI-080, REQ-UI-081, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_notification_message_bytes_max, limit.ui_shell_notification_detail_bytes_max, limit.ui_shell_notification_action_chars_max, limit.ui_shell_notification_max
- **Payload:** `{ notification: Notification }` (types.md §4). The reducer assigns `id` (a new `NotificationId`), `repeat` and `created_at`; it computes `expires_at` from the level duration (dialogs-notifications-progress.md §2) and `UiState::clock_seen` (ADR-0972). Input values of those three fields are ignored.
- **Result:** the notification appended (or the existing one deduplicated by its key)
- **Errors:** `err:ui.notification_invalid`
- **Undo:** none
- **Surfaces:** shell only, from `Effect::Notify` and from other commands' failures; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.byte_len(message(Notification)) < 1 or str.byte_len(message(Notification)) > limit.ui_shell_notification_message_bytes_max or str.byte_len(ui.detail_text(Notification)) > limit.ui_shell_notification_detail_bytes_max or str.has_control(message(Notification)) or str.char_len(ui.action_label(Notification)) > limit.ui_shell_notification_action_chars_max` | `err:ui.notification_invalid` | `REQ-UI-080`, `AC-UI-100.2` |
| 2 | `ui.has_dedupe_key(State, Notification)` | `ok(ui.notification_deduplicated(State, Notification), ui.stored_notification(State, Notification), [])` | `REQ-UI-081` |
| 3 | `true` | `ok(ui.notification_appended(State, Notification), ui.stored_notification(State, Notification), [])` | `REQ-UI-080`, `REQ-UI-081` |

`message(N)` is the `message` field of `N`; `ui.detail_text(N)` and `ui.action_label(N)` are the string of the `detail` field and of the `label` of the `action` field of `N`, and the empty string when the `Option` field is `None` (types.md §4), so an absent detail or action label is not over its limit (the cell names them `ui.` so that they do not shadow the `Option`-valued accessors of the fields). `str.byte_len(S)` and `str.char_len(S)` are the UTF-8 byte count and the Unicode scalar count of `S`; `str.has_control(S)` is true when `S` holds a Unicode control character. `ui.has_dedupe_key(State, N)` is true when `dedupe_key(N)` is `Some` and a visible notification of `notifications(ui(State))` has the same key. `ui.notification_deduplicated(State, N)` is the state in which that visible notification is replaced by the stored `N`, as dialogs-notifications-progress.md §2 states. `ui.notification_appended(State, N)` is the state in which the stored `N` is appended to `notifications(ui(State))`. `ui.stored_notification(State, N)` is `N` with `id` taken from `next_notification_id(ui(State))` and `repeat`, `created_at` and `expires_at` assigned as the reducer rules above state; for a deduplicated `N` the `repeat` is the old `repeat` plus one.


```noema ui.cmd.notify_post
def ui.detail_text :: notification -> str.
ui.detail_text(N) := case(detail(N), [ Some(D) => D, None() => "" ]).

def ui.action_label :: notification -> str.
ui.action_label(N) := case(action(N), [ Some(A) => label(A), None() => "" ]).

def ui.notif_visible :: app_state -> notification -> bool.
ui.notif_visible(State, N) :=
    case(expires_at(N), [ None() => true, Some(E) => ui.ts(ui.clock(State)) < ui.ts(E) ]).

def ui.ts :: timestamp -> int.
ui.ts(T) := case(T, [ Timestamp(V) => V ]).

def ui.notif_key_pos :: array(notification) -> str -> int -> int.
ui.notif_key_pos(Ns, K, I) :=
    ( I >= array.len(Ns) -> I
    ; dedupe_key(array.at(Ns, I)) == Some(K) -> I
    ; ui.notif_key_pos(Ns, K, I + 1) ).

def ui.has_dedupe_key :: app_state -> notification -> bool.
ui.has_dedupe_key(State, N) :=
    case(dedupe_key(N), [ Some(K) => ui.notif_visible_key(State, notifications(ui(State)), K, 0), None() => false ]).

def ui.notif_visible_key :: app_state -> array(notification) -> str -> int -> bool.
ui.notif_visible_key(State, Ns, K, I) :=
    ( I >= array.len(Ns) -> false
    ; ui.notif_visible(State, array.at(Ns, I)) and dedupe_key(array.at(Ns, I)) == Some(K) -> true
    ; ui.notif_visible_key(State, Ns, K, I + 1) ).

def ui.notif_old_repeat :: app_state -> array(notification) -> str -> int -> int.
ui.notif_old_repeat(State, Ns, K, I) :=
    ( I >= array.len(Ns) -> 0
    ; ui.notif_visible(State, array.at(Ns, I)) and dedupe_key(array.at(Ns, I)) == Some(K) -> repeat(array.at(Ns, I))
    ; ui.notif_old_repeat(State, Ns, K, I + 1) ).

def ui.notif_duration :: notification_level -> int.
ui.notif_duration(L) := case(L, [ Info() => 4000, Success() => 3000, Warning() => 8000, _ => 0 ]).

def ui.notif_expires :: app_state -> notification -> option(timestamp).
ui.notif_expires(State, N) :=
    case(clock_seen(ui(State)),
         [ None() => None()
         , Some(T) => ( ui.notif_duration(level(N)) == 0 -> None() ; Some(Timestamp(ui.ts(T) + ui.notif_duration(level(N)))) ) ]).

def ui.stored_notification :: app_state -> notification -> notification.
ui.stored_notification(State, N) :=
    Repeat is case(dedupe_key(N), [ Some(K) => ui.notif_old_repeat(State, notifications(ui(State)), K, 0) + 1, None() => 1 ]),
    Notification(NotificationId(next_notification_id(ui(State))), level(N), message(N), detail(N), action(N), dedupe_key(N),
                 Repeat, ui.clock(State), ui.notif_expires(State, N)).

def ui.notif_kept :: app_state -> array(notification) -> option(str) -> int -> array(notification) -> array(notification).
ui.notif_kept(State, Ns, Key, I, Acc) :=
    ( I >= array.len(Ns) -> Acc
    ; (\+ ui.notif_visible(State, array.at(Ns, I))) -> ui.notif_kept(State, Ns, Key, I + 1, Acc)
    ; (\+ case(Key, [ Some(_) => false, None() => true ])) and dedupe_key(array.at(Ns, I)) == Key -> ui.notif_kept(State, Ns, Key, I + 1, Acc)
    ; ui.notif_kept(State, Ns, Key, I + 1, array.push(Acc, array.at(Ns, I))) ).

def ui.notif_evict_pos :: array(notification) -> int -> int.
ui.notif_evict_pos(Ns, I) :=
    ( I >= array.len(Ns) -> 0
    ; case(level(array.at(Ns, I)), [ Error() => false, Progress() => false, _ => true ]) -> I
    ; ui.notif_evict_pos(Ns, I + 1) ).

def ui.notif_capped :: array(notification) -> array(notification).
ui.notif_capped(Ns) :=
    ( array.len(Ns) =< limit.ui_shell_notification_max -> Ns
    ; array.tabulate(array.len(Ns) - 1, J, array.at(Ns, ( J < ui.notif_evict_pos(Ns, 0) -> J ; J + 1 ))) ).

def ui.notif_posted :: app_state -> notification -> option(str) -> app_state.
ui.notif_posted(State, N, Key) :=
    Stored is ui.stored_notification(State, N),
    Next is ui.notif_capped(array.push(ui.notif_kept(State, notifications(ui(State)), Key, 0, array.empty()), Stored)),
    app_state.with_ui(State, ui_state.with_notifications(
        ui_state.with_next_notification_id(ui(State), next_notification_id(ui(State)) + 1), Next)).

def ui.notification_deduplicated :: app_state -> notification -> app_state.
ui.notification_deduplicated(State, N) := ui.notif_posted(State, N, dedupe_key(N)).

def ui.notification_appended :: app_state -> notification -> app_state.
ui.notification_appended(State, N) := ui.notif_posted(State, N, None()).
```

### cmd:ui.notify_dismiss — Dismiss a notification

- **Satisfies:** REQ-UI-081
- **Gating:** REQ-UI-081, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ notification: NotificationId }`
- **Result:** the notification removed
- **Errors:** none (dismissing an absent id is a no-op)
- **Undo:** none
- **Surfaces:** toast close control; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.notification_removed(State, Notification), none(), [])` | `REQ-UI-081` |

`ui.notification_removed(State, Id)` is `State` with the visible notification of id `Id` removed from `notifications(ui(State))`, and `State` unchanged when no visible notification has that id.


```noema ui.cmd.notify_dismiss
def ui.notification_removed :: app_state -> notification_id -> app_state.
ui.notification_removed(State, Id) :=
    app_state.with_ui(State, ui_state.with_notifications(ui(State), ui.notifs_without(State, notifications(ui(State)), Id, 0, array.empty()))).

def ui.notifs_without :: app_state -> array(notification) -> notification_id -> int -> array(notification) -> array(notification).
ui.notifs_without(State, Ns, Id, I, Acc) :=
    ( I >= array.len(Ns) -> Acc
    ; id(array.at(Ns, I)) == Id and ui.notif_visible(State, array.at(Ns, I)) -> ui.notifs_without(State, Ns, Id, I + 1, Acc)
    ; ui.notifs_without(State, Ns, Id, I + 1, array.push(Acc, array.at(Ns, I))) ).
```

### cmd:ui.focus_set — Move keyboard focus to a region

- **Satisfies:** REQ-UI-091, REQ-UI-093
- **Gating:** REQ-UI-091, REQ-UI-093, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ region: FocusRegion, via: FocusVia }`, with `FocusVia` one of `Keyboard` and `Pointer`; relative targets (`next`, `previous`) are resolved by the boundary with focus-and-keyboard.md §2 before submission, so the command always carries a concrete region
- **Result:** `UiState::focus` set to the region and `UiState::keyboard_modality` set to `via == Keyboard` (the focus ring rule of focus-and-keyboard.md §7, DEF-UI-R7-940). A pointer press in a region is submitted with `via: Pointer`; F6, Shift+F6, F10, Shift+F10, the Window menu rows and the first key press in the window while `keyboard_modality` is false (submitted for the current region) are submitted with `via: Keyboard`; MCP and CLI calls default to `Keyboard`. A payload written `{ region: R }` in a menu table or another shell document is shorthand for `{ region: R, via: Keyboard }`, except where the row says it is a pointer action (a tab click or a press in a region, which send `via: Pointer`)
- **Errors:** `err:ui.focus_target_missing`
- **Undo:** none
- **Surfaces:** `ui:menu.window.focus_menu`, `ui:menu.window.next_region`, `ui:menu.window.previous_region`; F6, Shift+F6, F10, Shift+F10; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.region_has_focusable(State, Region)` | `err:ui.focus_target_missing` | `REQ-UI-093`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.focus_applied(State, Region, Via), none(), [])` | `REQ-UI-091`, `REQ-UI-093` |

`ui.region_has_focusable(State, R)` is true when the current layout of the active workspace has a focusable element for region `R` (focus-and-keyboard.md §2). `ui.focus_applied(State, R, V)` is `State` with `focus` set to `R` and `keyboard_modality` set to `V == Keyboard`.

### cmd:ui.fullscreen_set — Set the fullscreen mode

- **Satisfies:** REQ-UI-042, REQ-UI-044
- **Gating:** REQ-UI-042, REQ-UI-044, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ mode: FullscreenMode }`
- **Result:** `UiState::fullscreen` set; the boundary requests the host window state for `Window`
- **Errors:** none
- **Undo:** none
- **Surfaces:** `ui:menu.view.canvas_fullscreen`, `ui:menu.view.window_fullscreen`; `Mod+Shift+F`, F11 (native; the browser keymap replaces F11 per menus-predicates.md §4); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.fullscreen_applied(State, Mode), none(), [])` | `REQ-UI-042`, `REQ-UI-044` |

`ui.fullscreen_applied(State, Mode)` is `State` with `fullscreen` set to `Mode`. The host window request is made by the boundary from that field and is not an effect of this command.


```noema ui.cmd.fullscreen
def ui.fullscreen_applied :: app_state -> fullscreen_mode -> app_state.
ui.fullscreen_applied(State, Mode) := app_state.with_ui(State, ui_state.with_fullscreen(ui(State), Mode)).
```


**Walks of the tree are bounded (WG-6877).** `dock.node_kind`, `dock.tabs_in`, `dock.active_in` and `dock.node_update` recurse on the nodes of a tree, whose depth is at most `DOCK_MAX_DEPTH = 24` (INV-UI-008), and each declares `bounded(depth(24))` for the application build.

**The active tree as definitions (WG-6739).** `ui.live_tree(State)` is the live tree of the active workspace (`layouts[workspace]`, which holds the active workspace by `UiState::workspace`'s invariant). `ui.node_kind(State, N)` is 0 when `N` is no node of it, 1 for a `Split`, 2 for a `Tabs` node: the root tree and the groups of the floating windows are searched, and the id of a floating window itself names no node (ledger WG-6739, row 4). `ui.node_in_tree`, `ui.is_split`, `ui.is_tabs_node` and `ui.tab_count` are the predicates the commands below name. `ui.tree_edited(State, N, Active, Collapsed, Ratio)` is `State` with, in the node `N`, `TabGroup::active` set to `Active` when it is `Some`, `TabGroup::collapsed` to `Collapsed` when `Some`, and the `size` of a split to `Permille(Ratio)` when `Ratio` is `Some` (docking.md sections 4.3 and 10); nothing else changes.

```noema ui.dock_helpers
def ui.live_tree :: app_state -> dock_tree.
ui.live_tree(State) := case(map.find(layouts(ui(State)), workspace(ui(State))), [ Some(T) => T, None() => ui.tree(Empty(), 0) ]).

def dock.node_kind :: dock_node -> node_id -> int.
dock.node_kind(N, Id) :=
    case(N, [ Empty() => 0
            , Split(S) => ( id(S) == Id -> 1
                          ; dock.node_kind(first(S), Id) > 0 -> dock.node_kind(first(S), Id)
                          ; dock.node_kind(second(S), Id) )
            , Tabs(G) => ( id(G) == Id -> 2 ; 0 ) ]).

def dock.float_kind :: array(floating_window) -> node_id -> int -> int.
dock.float_kind(Ws, Id, I) :=
    ( I >= array.len(Ws) -> 0
    ; id(group(array.at(Ws, I))) == Id -> 2
    ; dock.float_kind(Ws, Id, I + 1) ).

def ui.node_kind :: app_state -> node_id -> int.
ui.node_kind(State, Id) :=
    ( dock.node_kind(root(ui.live_tree(State)), Id) > 0 -> dock.node_kind(root(ui.live_tree(State)), Id)
    ; dock.float_kind(floating(ui.live_tree(State)), Id, 0) ).

def ui.node_in_tree :: app_state -> node_id -> bool.
ui.node_in_tree(State, Id) := ui.node_kind(State, Id) > 0.

def ui.is_split :: app_state -> node_id -> bool.
ui.is_split(State, Id) := ui.node_kind(State, Id) == 1.

def ui.is_tabs_node :: app_state -> node_id -> bool.
ui.is_tabs_node(State, Id) := ui.node_kind(State, Id) == 2.

def dock.tabs_in :: dock_node -> node_id -> int.
dock.tabs_in(N, Id) :=
    case(N, [ Empty() => 0 - 1
            , Split(S) => ( dock.tabs_in(first(S), Id) >= 0 -> dock.tabs_in(first(S), Id) ; dock.tabs_in(second(S), Id) )
            , Tabs(G) => ( id(G) == Id -> array.len(tabs(G)) ; 0 - 1 ) ]).

def dock.active_in :: dock_node -> node_id -> int.
dock.active_in(N, Id) :=
    case(N, [ Empty() => 0
            , Split(S) => ( dock.active_in(first(S), Id) > 0 -> dock.active_in(first(S), Id) ; dock.active_in(second(S), Id) )
            , Tabs(G) => ( id(G) == Id -> active(G) + 1 ; 0 ) ]).

def dock.float_tabs :: array(floating_window) -> node_id -> int -> int.
dock.float_tabs(Ws, Id, I) :=
    ( I >= array.len(Ws) -> 0
    ; id(group(array.at(Ws, I))) == Id -> array.len(tabs(group(array.at(Ws, I))))
    ; dock.float_tabs(Ws, Id, I + 1) ).

def ui.tab_count :: app_state -> node_id -> int.
ui.tab_count(State, Id) :=
    ( dock.tabs_in(root(ui.live_tree(State)), Id) >= 0 -> dock.tabs_in(root(ui.live_tree(State)), Id)
    ; dock.float_tabs(floating(ui.live_tree(State)), Id, 0) ).

def dock.group_update :: tab_group -> node_id -> option(u32) -> option(bool) -> tab_group.
dock.group_update(G, Id, Active, Collapsed) :=
    ( id(G) == Id -> TabGroup(id(G), tabs(G), case(Active, [ Some(A) => A, None() => active(G) ]),
                              case(Collapsed, [ Some(C) => C, None() => collapsed(G) ]))
    ; G ).

def dock.node_update :: dock_node -> node_id -> option(u32) -> option(bool) -> option(u16) -> dock_node.
dock.node_update(N, Id, Active, Collapsed, Ratio) :=
    case(N, [ Empty() => N
            , Split(S) => Split(SplitNode(id(S), axis(S),
                                          ( id(S) == Id -> case(Ratio, [ Some(P) => Permille(P), None() => size(S) ]) ; size(S) ),
                                          dock.node_update(first(S), Id, Active, Collapsed, Ratio),
                                          dock.node_update(second(S), Id, Active, Collapsed, Ratio)))
            , Tabs(G) => Tabs(dock.group_update(G, Id, Active, Collapsed)) ]).

def dock.tree_update :: dock_tree -> node_id -> option(u32) -> option(bool) -> option(u16) -> dock_tree.
dock.tree_update(T, Id, Active, Collapsed, Ratio) :=
    DockTree(dock.node_update(root(T), Id, Active, Collapsed, Ratio),
             array.tabulate(array.len(floating(T)), I,
                            FloatingWindow(id(array.at(floating(T), I)),
                                           dock.group_update(group(array.at(floating(T), I)), Id, Active, Collapsed),
                                           rect(array.at(floating(T), I)))),
             next_node_id(T), closed(T)).

note dock.node_kind :: bounded(depth(24)).
note dock.tabs_in :: bounded(depth(24)).
note dock.active_in :: bounded(depth(24)).
note dock.node_update :: bounded(depth(24)).

def ui.with_tree :: app_state -> dock_tree -> app_state.
ui.with_tree(State, T) :=
    app_state.with_ui(State, ui_state.with_layouts(ui(State), map.insert(layouts(ui(State)), workspace(ui(State)), T))).

def ui.tree_edited :: app_state -> node_id -> option(u32) -> option(bool) -> option(u16) -> app_state.
ui.tree_edited(State, Id, Active, Collapsed, Ratio) :=
    ui.with_tree(State, dock.tree_update(ui.live_tree(State), Id, Active, Collapsed, Ratio)).
```

### cmd:ui.rail_overlay_set — Open or close the overlay of an icon rail

- **Satisfies:** REQ-UI-035
- **Gating:** REQ-UI-035, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ group: Option<NodeId> }`
- **Result:** with `Some(g)`, `UiState::rail_overlay` set to `RailOverlay { group: g, return_focus: <the focus region before the command> }` (replacing any open overlay, which keeps its own `return_focus` only if it is the same group) and `UiState::focus` set to `FocusRegion::RailOverlay(g)`; with `None`, `rail_overlay` set to `None` and focus returned to its `return_focus` if that region is still visible, else to the first visible region of focus-and-keyboard.md §2. `None` with no overlay open changes nothing. The boundary sends `Some(g)` only for a group that the layout function draws as a rail (docking.md §5.5 and §10b), because the core holds no window size. `cmd:workspace.dock_move`, `cmd:workspace.group_move`, `cmd:panel.close` and `cmd:workspace.activate` set `rail_overlay` to `None` as part of their own result
- **Errors:** `err:workspace.node_not_found` (`g` is not a node of the active tree), `err:workspace.not_tab_group` (`g` is a node that is not a `Tabs` node)
- **Undo:** none
- **Surfaces:** the icon buttons of the rail strip, `Enter` or `Space` on a focused rail icon, `Escape` (focus-and-keyboard.md §6 item 4), a pointer press outside the overlay (docking.md §10b); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `option.is_some(Group) and (\+ ui.node_in_tree(State, option.value(Group)))` | `err:workspace.node_not_found` | `REQ-UI-035`, `AC-UI-100.2` |
| 2 | `option.is_some(Group) and (\+ ui.is_tabs_node(State, option.value(Group)))` | `err:workspace.not_tab_group` | `REQ-UI-035`, `AC-UI-100.2` |
| 3 | `option.is_some(Group)` | `ok(ui.rail_overlay_opened(State, option.value(Group)), none(), [])` | `REQ-UI-035` |
| 4 | `true` | `ok(ui.rail_overlay_closed(State), none(), [])` | `REQ-UI-035` |

`option.is_some(O)` is true when `O` is `Some(_)`, and `option.value(O)` is the value inside it. `ui.is_tabs_node(State, G)` is true when `G` is a `Tabs` node of the active tree (docking.md §2), and `ui.node_in_tree(State, N)` when `N` is a node of the active tree (cmd:workspace.resize_split). `ui.rail_overlay_opened(State, G)` is `State` with `rail_overlay` set to `RailOverlay { group: G, return_focus: focus(ui(State)) }` (keeping the open overlay's `return_focus` when it is for the same group) and `focus` set to `FocusRegion::RailOverlay(G)`. `ui.rail_overlay_closed(State)` is `State` with `rail_overlay` set to `None` and focus returned as the Result text states, and `State` unchanged when no overlay is open. `ui.is_tabs_node` and `ui.region_has_focusable` are the predicates of the layout of the active tree.


```noema ui.cmd.rail_overlay
def ui.rail_overlay_opened :: app_state -> node_id -> app_state.
ui.rail_overlay_opened(State, G) :=
    Kept is case(rail_overlay(ui(State)),
                 [ Some(O) => ( group(O) == G -> return_focus(O) ; focus(ui(State)) ), None() => focus(ui(State)) ]),
    app_state.with_ui(State, ui_state.with_focus(ui_state.with_rail_overlay(ui(State), Some(RailOverlay(G, Kept))), RailOverlay(G))).
```

### cmd:ui.open_external — Open an external page

- **Satisfies:** REQ-UI-100
- **Gating:** REQ-UI-100
- **Effects:** eff:OpenExternal
- **Limits:** none
- **Payload:** `{ target: HelpTarget }`
- **Result:** `Effect::OpenExternal` with the URL of the target
- **Errors:** none
- **Undo:** none
- **Surfaces:** `ui:menu.help.documentation`, `ui:menu.help.report_issue`, `ui:menu.help.changelog`, `ui:menu.help.licenses`; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(State, none(), [OpenExternal(ui.help_url(Target))])` | `REQ-UI-100` |

`ui.help_url(T)` is the URL of the `HelpTarget` `T`, a string: the flattened payload of `OpenExternal` in the effect list (owner decision D12).

## 2. Commands in the `workspace` namespace

Built-in workspaces are constants (ADR-0973). `cmd:workspace.reset_layout` restores a built-in live tree from its constant; it never
changes the constant.

### type:WorkspaceRef — A workspace id or the active workspace

- **Owner:** UI

`WorkspaceRef` is the payload type of `cmd:workspace.save_preset` and `cmd:workspace.reset_layout`: a workspace named by its id, or the workspace that is active when the command runs.

```rust
pub enum WorkspaceRef { Workspace(WorkspaceId), Active }
```

### type:WorkspaceCommand — Payload enum of the `workspace` namespace

- **Owner:** UI

One variant per `cmd:workspace.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum WorkspaceCommand {
    Activate { workspace: WorkspaceId },
    SavePreset { name: String, from: WorkspaceRef, overwrite: bool },
    DeletePreset { workspace: WorkspaceId },
    ResetLayout { workspace: WorkspaceRef },
    DockMove { source: TabRef, target: DropTarget },
    GroupMove { group: NodeId, target: DropTarget },
    ResizeSplit { split: NodeId, permille: u16 },
    SelectTab { group: NodeId, index: u32 },
    Export { workspace: WorkspaceId },
    Import { text: String },
}
```

### cmd:workspace.activate — Activate a workspace

- **Satisfies:** REQ-UI-051
- **Gating:** REQ-UI-051, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ workspace: WorkspaceId }`
- **Result:** `UiState::workspace` set to the target; its live tree (`UiState::layouts[target]`) is shown with document tabs reconciled (docking.md §3.1). Panels are not closed. No project revision is created
- **Errors:** `err:workspace.unknown`
- **Undo:** none (layout changes are not undoable; ADR-0973)
- **Surfaces:** `ui:menu.window.workspaces` submenu; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.workspace_known(State, Workspace)` | `err:workspace.unknown` | `REQ-UI-051`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.workspace_activated(State, Workspace), none(), [])` | `REQ-UI-051` |

`ui.workspace_known(State, W)` is true when `W` is a key of `layouts(ui(State))` (types.md §1). `ui.workspace_activated(State, W)` is `State` with `workspace` set to `W` and its live tree shown with document tabs reconciled (docking.md §3.1); no panel is closed and no project revision is created.


```noema ui.cmd.workspace_activate
def ui.workspace_known :: app_state -> workspace_id -> bool.
ui.workspace_known(State, W) := map.has(layouts(ui(State)), W).

def ui.workspace_activated :: app_state -> workspace_id -> app_state.
ui.workspace_activated(State, W) :=
    app_state.with_ui(State, ui_state.with_rail_overlay(ui_state.with_workspace(ui(State), W), None())).
```

The tree of `W` is not rewritten by the activation: the document tabs are reconciled by `reconcile_documents` where the view model is derived and where a layout is written (docking.md section 3.1, "without a second writer"), so `ui.workspace_activated` sets `workspace` and, as the text of `cmd:ui.rail_overlay_set` states, `rail_overlay` to `None` (ledger WG-6739, row 5).

### cmd:workspace.save_preset — Save the live layout as a user preset

- **Satisfies:** REQ-UI-052, REQ-UI-055
- **Gating:** REQ-UI-052, REQ-UI-055, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_preset_name_scalars_max, limit.ui_shell_presets_per_workspace_max, limit.ui_shell_presets_total_max
- **Payload:** `{ name: String, from: WorkspaceRef, overwrite: bool }` (`overwrite` defaults to false; name 1 to 40 scalar values after trimming, no control characters; workspaces-presets.md §4)
- **Result:** a new user preset `ui:ws.user.<template>.<slug>` with origin `User`, the live tree of `from` as its tree, and `<template>` the built-in workspace that `from` is or derives from. Built-in workspaces are never saved over. With `overwrite` set, an existing user preset of the same id is replaced
- **Errors:** `err:workspace.name_invalid`, `err:workspace.name_taken`, `err:workspace.limit_reached`
- **Undo:** none
- **Surfaces:** `ui:menu.window.save_workspace`; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.char_len(str.trim(Name)) < 1 or str.char_len(str.trim(Name)) > limit.ui_shell_preset_name_scalars_max or str.has_control(str.trim(Name))` | `err:workspace.name_invalid` | `REQ-UI-055`, `AC-UI-100.2` |
| 2 | `(ui.preset_exists(State, ui.source_of(State, From), str.trim(Name)) and (\+ Overwrite)) or ui.is_builtin_name(str.trim(Name))` | `err:workspace.name_taken` | `REQ-UI-052`, `AC-UI-100.2` |
| 3 | `(\+ ui.preset_exists(State, ui.source_of(State, From), str.trim(Name))) and (ui.preset_count_of(State, ui.source_of(State, From)) >= limit.ui_shell_presets_per_workspace_max or ui.preset_count(State) >= limit.ui_shell_presets_total_max)` | `err:workspace.limit_reached` | `REQ-UI-055`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.preset_saved(State, ui.source_of(State, From), str.trim(Name), Overwrite), ui.preset_id(State, ui.source_of(State, From), str.trim(Name)), [])` | `REQ-UI-052`, `REQ-UI-055` |

`ui.source_of(State, F)` is the `WorkspaceId` `F` names, which is `workspace(ui(State))` when `F` is `active`. `str.trim(S)` removes the leading and trailing white space of `S` as workspaces-presets.md §4 states, and `str.char_len`, `str.has_control` are those of §1. `ui.is_builtin_name(N)` is true when `N` is the name of a built-in workspace. `ui.preset_id(State, W, N)` is the id `ui:ws.user.<template>.<slug>` of workspaces-presets.md §4, with `<template>` the built-in workspace `W` is or derives from and `<slug>` derived from `N` by the rule there. `ui.preset_exists(State, W, N)` is true when a user preset with id `ui.preset_id(State, W, N)` is in `Preferences::user_workspaces`. `ui.preset_count_of(State, W)` is the number of user presets of template `W`, and `ui.preset_count(State)` the number in all. `ui.preset_saved(State, W, N, O)` is `State` with a user preset of origin `User` added, or replacing the preset of the same id when `O` is set, and its tree is the live tree of `W`.

### cmd:workspace.delete_preset — Delete a user preset

- **Satisfies:** REQ-UI-053
- **Gating:** REQ-UI-053, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ workspace: WorkspaceId }`
- **Result:** the user preset removed from `Preferences::user_workspaces`; if it was active, `ui:ws.pixel_edit` becomes active
- **Errors:** `err:workspace.builtin_readonly`, `err:workspace.unknown`
- **Undo:** none
- **Surfaces:** `ui:menu.window.manage_workspaces` (via the form, panel or submenu it opens) dialog; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.is_builtin(Workspace)` | `err:workspace.builtin_readonly` | `REQ-UI-053`, `AC-UI-100.2` |
| 2 | `\+ ui.workspace_known(State, Workspace)` | `err:workspace.unknown` | `REQ-UI-053`, `AC-UI-100.2` |
| 3 | `true` | `ok(ui.preset_deleted(State, Workspace), none(), [])` | `REQ-UI-053` |

`ui.is_builtin(W)` is true when `W` is one of the built-in workspace ids (ADR-0973). `ui.preset_deleted(State, W)` is `State` with the user preset `W` removed from `Preferences::user_workspaces`, and with `workspace` set to `'ui:ws.pixel_edit'` when `W` was active.


```noema ui.cmd.workspace_delete
def ui.preset_deleted :: app_state -> workspace_id -> app_state.
ui.preset_deleted(State, W) :=
    Gone is app_state.with_ui(State, ui_state.with_layouts(ui(State), map.remove(layouts(ui(State)), W))),
    Prefs is ui.with_prefs(Gone, preferences.with_user_workspaces(prefs(ui(Gone)), map.remove(user_workspaces(prefs(ui(Gone))), W))),
    ( workspace(ui(State)) == W -> app_state.with_ui(Prefs, ui_state.with_workspace(ui(Prefs), WorkspaceId("ui:ws.pixel_edit")))
    ; Prefs ).
```

### cmd:workspace.reset_layout — Restore a built-in workspace from its constant

- **Satisfies:** REQ-UI-053
- **Gating:** REQ-UI-053, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ workspace: WorkspaceRef }`
- **Result:** the live tree of a built-in workspace is replaced by `preset(id)` (workspaces-presets.md §2); the workspace is no longer `modified`
- **Errors:** `err:workspace.unknown`, `err:workspace.not_builtin` (a user preset cannot be reset)
- **Undo:** none
- **Surfaces:** `ui:menu.window.reset_workspace`; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.workspace_known(State, ui.source_of(State, Workspace))` | `err:workspace.unknown` | `REQ-UI-053`, `AC-UI-100.2` |
| 2 | `\+ ui.is_builtin(ui.source_of(State, Workspace))` | `err:workspace.not_builtin` | `REQ-UI-053`, `AC-UI-100.2` |
| 3 | `true` | `ok(ui.layout_reset(State, ui.source_of(State, Workspace)), none(), [])` | `REQ-UI-053` |

`ui.source_of` is the function of cmd:workspace.save_preset. `ui.layout_reset(State, W)` is `State` with the live tree of `W` replaced by `preset(W)`, the constant of the built-in workspace `W` (workspaces-presets.md §2), and `W` no longer marked modified.


```noema ui.cmd.workspace_reset
def ui.source_of :: app_state -> workspace_ref -> workspace_id.
ui.source_of(State, F) := case(F, [ Workspace(W) => W, Active() => workspace(ui(State)) ]).

def ui.is_builtin :: workspace_id -> bool.
ui.is_builtin(W) := map.has(ui.layouts, W).

def ui.layout_reset_to :: app_state -> workspace_id -> dock_tree -> app_state.
ui.layout_reset_to(State, W, Built) :=
    Reset is app_state.with_ui(State, ui_state.with_layouts(ui(State), map.insert(layouts(ui(State)), W, Built))),
    ui.with_prefs(Reset, preferences.with_builtin_layouts(prefs(ui(Reset)), map.remove(builtin_layouts(prefs(ui(Reset))), W))).

def ui.layout_reset :: app_state -> workspace_id -> app_state.
ui.layout_reset(State, W) :=
    case(map.find(ui.layouts, W), [ None() => State, Some(Built) => ui.layout_reset_to(State, W, Built) ]).
```

### cmd:workspace.dock_move — Move a tab or panel to a drop target

- **Satisfies:** REQ-UI-031, REQ-UI-033
- **Gating:** REQ-UI-031, REQ-UI-033, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_dock_nodes_max
- **Payload:** `{ source: TabRef, target: DropTarget }` (docking.md §4.2 and §8.4)
- **Result:** the tree after `dock_move` (docking.md §4.2)
- **Errors:** `err:panel.not_dockable` (the source is `TabRef::Panel(ui:panel.viewport)`, checked first), `err:workspace.invalid_target`, `err:workspace.node_not_found`, `err:workspace.tree_limit_exceeded`
- **Undo:** none
- **Surfaces:** drag of a tab header (gesture committed on release, ADR-0956); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.is_viewport_tab(Source)` | `err:panel.not_dockable` | `REQ-UI-031`, `AC-UI-100.2` |
| 2 | `ui.drop_invalid(State, Source, Target)` | `err:workspace.invalid_target` | `REQ-UI-031`, `AC-UI-100.2` |
| 3 | `ui.referenced_node_missing(State, Source, Target)` | `err:workspace.node_not_found` | `REQ-UI-031`, `AC-UI-100.2` |
| 4 | `ui.node_count_after_move(State, Source, Target) > limit.ui_shell_dock_nodes_max` | `err:workspace.tree_limit_exceeded` | `REQ-UI-031`, `AC-UI-100.2` |
| 5 | `true` | `ok(ui.dock_moved(State, Source, Target), ui.tree_after_move(State, Source, Target), [])` | `REQ-UI-031`, `REQ-UI-033` |

`ui.is_viewport_tab(S)` is true when `S` is the tab of the viewport panel `'ui:panel.viewport'`. `ui.drop_invalid(State, S, T)` is true when drop target `T` is not valid for the tab `S`, for example a document tab dropped on a panel group (docking.md §4.2 and §8.4). `ui.referenced_node_missing(State, S, T)` is true when a `NodeId` that `S` or `T` names is not a node of the active tree. `ui.tree_after_move(State, S, T)` is the tree after the move of docking.md §4.2, and `ui.node_count_after_move` counts its nodes (root, floating windows and groups, testing.md). `ui.dock_moved(State, S, T)` is `State` with the active tree replaced by `ui.tree_after_move(State, S, T)` and `rail_overlay` set to `None` (cmd:ui.rail_overlay_set).

### cmd:workspace.group_move — Move a whole tab group to a drop target

- **Satisfies:** REQ-UI-031
- **Gating:** REQ-UI-031, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_dock_nodes_max
- **Payload:** `{ group: NodeId, target: DropTarget }` (docking.md §4.9 and §8.4)
- **Result:** the tree after `group_move` (docking.md §4.9); the group's tabs keep their order and active tab
- **Errors:** `err:workspace.invalid_target`, `err:workspace.node_not_found`, `err:workspace.tree_limit_exceeded`
- **Undo:** none
- **Surfaces:** drag of a tab group's title bar (gesture committed on release, ADR-0956); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.drop_invalid(State, Group, Target)` | `err:workspace.invalid_target` | `REQ-UI-031`, `AC-UI-100.2` |
| 2 | `ui.referenced_node_missing(State, Group, Target)` | `err:workspace.node_not_found` | `REQ-UI-031`, `AC-UI-100.2` |
| 3 | `ui.node_count_after_group_move(State, Group, Target) > limit.ui_shell_dock_nodes_max` | `err:workspace.tree_limit_exceeded` | `REQ-UI-031`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.group_moved(State, Group, Target), ui.tree_after_group_move(State, Group, Target), [])` | `REQ-UI-031` |

`ui.drop_invalid(State, G, T)` is true when `T` is not a valid drop target for the group `G` (docking.md §4.9 and §8.4). `ui.referenced_node_missing` is the function of cmd:workspace.dock_move. `ui.tree_after_group_move(State, G, T)` is the tree after the move of docking.md §4.9, in which the group keeps its tab order and active tab; `ui.node_count_after_group_move` counts its nodes as cmd:workspace.dock_move states. `ui.group_moved(State, G, T)` is `State` with the active tree replaced by that tree and `rail_overlay` set to `None` (cmd:ui.rail_overlay_set).

### cmd:workspace.resize_split — Set a split ratio

- **Satisfies:** REQ-UI-032
- **Gating:** REQ-UI-032, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_split_ratio_min, limit.ui_shell_split_ratio_max
- **Payload:** `{ split: NodeId, permille: u16 }` (50 to 950; docking.md §4.3)
- **Result:** the split ratio set; minimum sizes are enforced by clamping (docking.md §5)
- **Errors:** `err:workspace.node_not_found`, `err:workspace.not_split`, `err:workspace.ratio_out_of_range`
- **Undo:** none
- **Surfaces:** splitter drag (committed on release); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.node_in_tree(State, Split)` | `err:workspace.node_not_found` | `REQ-UI-032`, `AC-UI-100.2` |
| 2 | `\+ ui.is_split(State, Split)` | `err:workspace.not_split` | `REQ-UI-032`, `AC-UI-100.2` |
| 3 | `Permille < limit.ui_shell_split_ratio_min or Permille > limit.ui_shell_split_ratio_max` | `err:workspace.ratio_out_of_range` | `REQ-UI-032`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.split_ratio_set(State, Split, Permille), none(), [])` | `REQ-UI-032` |

`ui.node_in_tree(State, N)` is true when `N` is a node of the active tree, and `ui.is_split(State, N)` when that node is a `Split` (docking.md §2). `ui.split_ratio_set(State, N, P)` is `State` with the ratio of split `N` set to `P` permille, the sizes of its children clamped by docking.md §5.

### cmd:workspace.select_tab — Make a tab active in its group

- **Satisfies:** REQ-UI-033, REQ-UI-037
- **Gating:** REQ-UI-033, REQ-UI-037, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ group: NodeId, index: u32 }`
- **Result:** `TabGroup::active` set to `index`
- **Errors:** `err:workspace.node_not_found`, `err:workspace.not_tab_group`, `err:workspace.index_out_of_range`
- **Undo:** none
- **Surfaces:** tab click; `Ctrl+Tab` and `Ctrl+Shift+Tab` inside a focused tab strip; activating a document tab is the ordered list of documents-and-fullscreen.md §1: PER's `cmd:document.activate`, then this command, then `cmd:ui.focus_set`; this command changes `TabGroup::active` only and never `SessionState.active_document`; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.node_in_tree(State, Group)` | `err:workspace.node_not_found` | `REQ-UI-033`, `AC-UI-100.2` |
| 2 | `\+ ui.is_tabs_node(State, Group)` | `err:workspace.not_tab_group` | `REQ-UI-033`, `AC-UI-100.2` |
| 3 | `Index >= ui.tab_count(State, Group)` | `err:workspace.index_out_of_range` | `REQ-UI-033`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.tab_selected(State, Group, Index), none(), [])` | `REQ-UI-033`, `REQ-UI-037` |

`ui.tab_count(State, G)` is the number of tabs of the `Tabs` node `G`. `ui.tab_selected(State, G, I)` is `State` with `TabGroup::active` of `G` set to `I`; `SessionState.active_document` is unchanged. `ui.is_tabs_node` and `ui.node_in_tree` are the functions of cmd:ui.rail_overlay_set and cmd:workspace.resize_split: a node that is in the tree and is not a `Tabs` node is `err:workspace.not_tab_group`, and a `NodeId` that is not in the tree is `err:workspace.node_not_found`.


```noema ui.cmd.workspace_tree
def ui.split_ratio_set :: app_state -> node_id -> u16 -> app_state.
ui.split_ratio_set(State, N, P) := ui.tree_edited(State, N, None(), None(), Some(P)).

def ui.tab_selected :: app_state -> node_id -> u32 -> app_state.
ui.tab_selected(State, G, I) := ui.tree_edited(State, G, Some(I), None(), None()).
```

### cmd:workspace.export — Export a layout as text

- **Satisfies:** REQ-UI-055
- **Gating:** REQ-UI-055, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ workspace: WorkspaceId }`
- **Result:** the `eidovra.layout` document (workspaces-presets.md §5) returned as text; the boundary writes the file
- **Errors:** `err:workspace.unknown`
- **Undo:** none
- **Surfaces:** `ui:menu.window.manage_workspaces` (via the form, panel or submenu it opens); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.workspace_known(State, Workspace)` | `err:workspace.unknown` | `REQ-UI-055`, `AC-UI-100.2` |
| 2 | `true` | `ok(State, ui.layout_text(State, Workspace), [])` | `REQ-UI-055` |

`ui.layout_text(State, W)` is the `eidovra.layout` document of workspace `W` (workspaces-presets.md §5), as text. The command changes no state.

### cmd:workspace.import — Import a layout from text

- **Satisfies:** REQ-UI-054, REQ-UI-055
- **Gating:** REQ-UI-054, REQ-UI-055, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_preset_record_bytes_max, limit.ui_shell_layout_schema_version
- **Payload:** `{ text: String }` (at most `PRESET_RECORD_MAX_BYTES`, 16384 bytes; format of workspaces-presets.md §6.1)
- **Result:** a user preset added with origin `User` (an imported preset is an ordinary user preset: `WorkspaceOrigin` has no `Imported` value, DEF-UI-R11-546), not made active
- **Errors:** `err:workspace.layout_too_large`, `err:workspace.layout_invalid`, `err:workspace.layout_version_unsupported`, `err:workspace.name_taken`, `err:workspace.limit_reached`
- **Undo:** none
- **Surfaces:** `ui:menu.window.manage_workspaces` (via the form, panel or submenu it opens); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.byte_len(Text) > limit.ui_shell_preset_record_bytes_max` | `err:workspace.layout_too_large` | `REQ-UI-054`, `AC-UI-100.2` |
| 2 | `\+ ui.layout_valid(Text)` | `err:workspace.layout_invalid` | `REQ-UI-054`, `AC-UI-100.2` |
| 3 | `ui.layout_schema(Text) \== limit.ui_shell_layout_schema_version` | `err:workspace.layout_version_unsupported` | `REQ-UI-054`, `AC-UI-100.2` |
| 4 | `ui.imported_name_taken(State, Text)` | `err:workspace.name_taken` | `REQ-UI-055`, `AC-UI-100.2` |
| 5 | `ui.import_over_limit(State, Text)` | `err:workspace.limit_reached` | `REQ-UI-055`, `AC-UI-100.2` |
| 6 | `true` | `ok(ui.preset_imported(State, Text), none(), [])` | `REQ-UI-054`, `REQ-UI-055` |

`ui.layout_valid(Text)` is true when `Text` parses and its trees satisfy INV-UI-001 to INV-UI-008 and its identifiers and sizes are valid (workspaces-presets.md §6.1). Unknown panel ids are not part of this test, since they are a warning on load (`err:workspace.layout_panel_unknown`, workspaces-presets.md §5.3), and the schema version is not part of it either. `ui.layout_schema(Text)` is the `schema` field of the layout text (workspaces-presets.md §6.1). `ui.imported_name_taken(State, Text)` is true when the id that cmd:workspace.save_preset derives from the name of the layout already exists as a user preset, or the name is a built-in name. `ui.import_over_limit(State, Text)` is true when importing the layout as a new user preset would exceed `limit.ui_shell_presets_per_workspace_max` for its template, or `limit.ui_shell_presets_total_max` in all. `ui.preset_imported(State, Text)` is `State` with a user preset of origin `User` added, and `workspace` unchanged.

## 3. Commands in the `panel` namespace

Panel placement is the dock move of §2 (docking.md §4.2 and §4.6); this namespace holds the three panel-level commands that are not a drop.

### type:PanelCommand — Payload enum of the `panel` namespace

- **Owner:** UI

One variant per `cmd:panel.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PanelCommand {
    Open { panel: PanelId, placement: PanelPlacement },
    Close { panel: PanelId },
    SetCollapsed { group: NodeId, collapsed: bool },
}
```

### cmd:panel.open — Open a panel

- **Satisfies:** REQ-UI-036, REQ-UI-121
- **Gating:** REQ-UI-036, REQ-UI-121, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_dock_nodes_max
- **Payload:** `{ panel: PanelId, placement: PanelPlacement }` where `PanelPlacement` is defined in docking.md §4.6: `Restore`, `Tab { group: NodeId }`, `Edge { group: NodeId, side: DockSide }` or `Float { rect: Option<FloatRect> }`
- **Result:** the panel placed; a singleton already open is focused instead of duplicated
- **Errors:** `err:panel.unknown`, `err:panel.not_dockable`, `err:workspace.node_not_found`, `err:workspace.not_tab_group`, `err:workspace.tree_limit_exceeded`
- **Undo:** none
- **Surfaces:** Window › Panels submenu, `ui:menu.window.jobs`, `ui:menu.help.show_log`, `ui:menu.tools.brushes`, and activations of `ui:statusbar.*` segments (panel-registry.md §3); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.is_panel(Panel)` | `err:panel.unknown` | `REQ-UI-036`, `AC-UI-100.2` |
| 2 | `ui.is_viewport(Panel)` | `err:panel.not_dockable` | `REQ-UI-036`, `AC-UI-100.2` |
| 3 | `ui.is_singleton_open(State, Panel)` | `ok(ui.panel_focused(State, Panel), ui.tab_of(State, Panel), [])` | `REQ-UI-036` |
| 4 | `ui.placement_group_missing(State, Placement)` | `err:workspace.node_not_found` | `REQ-UI-036`, `AC-UI-100.2` |
| 5 | `ui.placement_group_not_tabs(State, Placement)` | `err:workspace.not_tab_group` | `REQ-UI-036`, `AC-UI-100.2` |
| 6 | `ui.node_count_after_open(State, Panel, Placement) > limit.ui_shell_dock_nodes_max` | `err:workspace.tree_limit_exceeded` | `REQ-UI-036`, `AC-UI-100.2` |
| 7 | `true` | `ok(ui.panel_placed(State, Panel, Placement), ui.tab_of(ui.panel_placed(State, Panel, Placement), Panel), [])` | `REQ-UI-036`, `REQ-UI-121` |

`ui.is_panel(P)` is true when `P` is a row of panel-registry.md §1. `ui.is_viewport(P)` is true when `P` is `'ui:panel.viewport'`, which is not a tab (cmd:workspace.dock_move). `ui.placement_group_missing(State, Pl)` is true when `Pl` is `Tab` or `Edge` and its group is not a node of the active tree (cmd:ui.rail_overlay_set). `ui.placement_group_not_tabs(State, Pl)` is true when `Pl` is `Tab` or `Edge`, its group is a node of the active tree, and that node is not a `Tabs` node (`err:workspace.not_tab_group`). A singleton that is already open is focused by row 3 before any placement is checked, since a focused panel places nothing. `ui.is_singleton_open(State, P)` is true when `P` is a singleton panel of panel-registry.md §1 and is open in the active workspace (its `open` value in qry:panel.list). `ui.node_count_after_open(State, P, Pl)` is the node count of the tree after the placement of docking.md §4.6. `ui.panel_focused(State, P)` is `State` with `focus` set to the region of the open panel `P`. `ui.panel_placed(State, P, Pl)` is `State` with `P` placed as `Pl` states (docking.md §4.6) and `rail_overlay` set to `None`. `ui.tab_of(State, P)` is the `TabRef` of `P` in the active tree of `State`.

### cmd:panel.close — Close a panel

- **Satisfies:** REQ-UI-036
- **Gating:** REQ-UI-036, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId }`
- **Result:** the tab removed; the slot is recorded in `closed` for `Restore` (docking.md §4.4)
- **Errors:** `err:panel.not_dockable` (the panel is the viewport, checked first), `err:panel.not_open`, `err:panel.not_in_layout`
- **Undo:** none
- **Surfaces:** tab close control; Window › Panels submenu; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.is_viewport(Panel)` | `err:panel.not_dockable` | `REQ-UI-036`, `AC-UI-100.2` |
| 2 | `\+ ui.is_open(State, Panel)` | `err:panel.not_open` | `REQ-UI-036`, `AC-UI-100.2` |
| 3 | `\+ ui.has_tab(State, Panel)` | `err:panel.not_in_layout` | `REQ-UI-036`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.panel_closed(State, Panel), none(), [])` | `REQ-UI-036` |

`ui.is_open(State, P)` is true when `P` is open in the active workspace (the `open` value of qry:panel.list). `ui.has_tab(State, P)` is true when the active tree has a tab of `P`. `ui.panel_closed(State, P)` is `State` with that tab removed and its slot recorded in `closed` (docking.md §4.4). `ui.is_viewport` is the function of cmd:panel.open.

### cmd:panel.set_collapsed — Collapse or expand a tab group

- **Satisfies:** REQ-UI-035
- **Gating:** REQ-UI-035, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ group: NodeId, collapsed: bool }`
- **Result:** `TabGroup::collapsed` set; the expanded size is kept (docking.md §10)
- **Errors:** `err:workspace.node_not_found`, `err:workspace.not_tab_group`
- **Undo:** none
- **Surfaces:** collapse control on the tab strip; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.node_in_tree(State, Group)` | `err:workspace.node_not_found` | `REQ-UI-035`, `AC-UI-100.2` |
| 2 | `\+ ui.is_tabs_node(State, Group)` | `err:workspace.not_tab_group` | `REQ-UI-035`, `AC-UI-100.2` |
| 3 | `true` | `ok(ui.group_collapsed_set(State, Group, Collapsed), none(), [])` | `REQ-UI-035` |

`ui.group_collapsed_set(State, G, C)` is `State` with `TabGroup::collapsed` of `G` set to `C`, the expanded size kept (docking.md §10).


```noema ui.cmd.panel_collapsed
def ui.group_collapsed_set :: app_state -> node_id -> bool -> app_state.
ui.group_collapsed_set(State, G, C) := ui.tree_edited(State, G, None(), Some(C), None()).
```

## 4. Commands in the `prefs` namespace

### type:PrefsCommand — Payload enum of the `prefs` namespace

- **Owner:** UI

One variant per `cmd:prefs.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PrefsCommand {
    Set { change: PreferenceChange },
    Reset { scope: PrefScope },
    KeymapBind { command: CommandRef, args: KeymapArgs, chord: Option<Chord>, unbind: bool, replace: bool, profile: KeymapProfile, context: KeymapContext },
    RecentAdd { entry: RecentEntry },
    RecentClear,
}
```

### cmd:prefs.set — Change one preference

- **Satisfies:** REQ-UI-101, REQ-UI-100
- **Gating:** REQ-UI-101, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_interface_scale_min, limit.ui_shell_interface_scale_max, limit.ui_shell_interface_scale_step
- **Payload:** `{ change: PreferenceChange }` (types.md §2)
- **Result:** the preference stored; the write is coalesced to at most one file write per 500 ms (workspaces-presets.md §4)
- **Errors:** `err:prefs.value_out_of_range`, `err:ui.scale_out_of_range` (a `UiScale` change outside 75..=200 or not a multiple of 5; every other out-of-range value is `err:prefs.value_out_of_range`, including an invalid `Extra` key or an `Input` value outside the ranges of `editor/non-destructive/pt-input.md` §2), `err:prefs.gpu_backend_unavailable`
- **Undo:** none
- **Surfaces:** the density choice `Density(Compact)` or `Density(Standard)` of the Preferences dialog; `ui:menu.settings.theme_system`, `ui:menu.settings.theme_light`, `ui:menu.settings.theme_dark`, `ui:menu.settings.ui_scale`, `ui:menu.settings.gpu_backend`; the Preferences dialog; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.change_out_of_range(Change)` | `err:prefs.value_out_of_range` | `REQ-UI-101`, `AC-UI-101.1`, `AC-UI-100.2` |
| 2 | `ui.is_scale_change(Change) and (ui.scale_of(Change) < limit.ui_shell_interface_scale_min or ui.scale_of(Change) > limit.ui_shell_interface_scale_max or ui.scale_of(Change) rem limit.ui_shell_interface_scale_step \== 0)` | `err:ui.scale_out_of_range` | `REQ-UI-101`, `AC-UI-101.1`, `AC-UI-100.2` |
| 3 | `ui.gpu_backend_unavailable(State, Change)` | `err:prefs.gpu_backend_unavailable` | `REQ-UI-101`, `AC-UI-100.2` |
| 4 | `true` | `ok(ui.preference_set(State, Change), none(), [])` | `REQ-UI-101`, `REQ-UI-100` |

`ui.change_out_of_range(C)` is true when the value of `C` is outside its stated range in `Preferences` (types.md §4; for `Tooltips`, a `tips_delay_ms` above 2000 or not a multiple of 50), except a `UiScale` value, which row 2 decides. `ui.is_scale_change(C)` is true when `C` is the `UiScale` variant of `PreferenceChange` (types.md §2), and `ui.scale_of(C)` is its percentage. `ui.gpu_backend_unavailable(State, C)` is true when `C` is the `GpuBackend` variant naming a backend that is not available on this host. No `PreferenceChange` variant names a command (types.md §2), so this command has no unknown-command refusal; `err:prefs.unknown_command` is raised by `cmd:prefs.keymap_bind` only. `ui.preference_set(State, C)` is `State` with the preference of `C` stored in `Preferences` (types.md §2) and every other field unchanged; the file write is the boundary's (workspaces-presets.md §5.2), not an effect of this command.


```noema ui.cmd.prefs_set
def ui.with_prefs :: app_state -> preferences -> app_state.
ui.with_prefs(State, P) := app_state.with_ui(State, ui_state.with_prefs(ui(State), P)).

def ui.change_out_of_range :: preference_change -> bool.
ui.change_out_of_range(C) :=
    case(C, [ Tooltips(T) => ( tips_delay_ms(T) > 2000 or \+ (tips_delay_ms(T) rem 50 == 0) ), _ => false ]).

def ui.is_scale_change :: preference_change -> bool.
ui.is_scale_change(C) := case(C, [ UiScale(_) => true, _ => false ]).

def ui.scale_of :: preference_change -> int.
ui.scale_of(C) := case(C, [ UiScale(S) => case(S, [ UiScale(V) => V ]), _ => 0 ]).

def ui.backend_available :: platform_profile -> gpu_backend_preference -> bool.
ui.backend_available(Profile, B) :=
    case(B, [ Auto() => true
            , Dx12() => case(Profile, [ NativeWindows() => true, _ => false ])
            , Vulkan() => case(Profile, [ NativeWindows() => true, NativeLinux() => true, _ => false ])
            , Metal() => case(Profile, [ NativeMacOs() => true, _ => false ])
            , Gl() => case(Profile, [ NativeLinux() => true, _ => false ])
            , WebGpu() => case(Profile, [ Browser() => true, _ => false ]) ]).

def ui.gpu_backend_unavailable :: app_state -> preference_change -> bool.
ui.gpu_backend_unavailable(State, C) :=
    case(C, [ GpuBackend(B) => \+ ui.backend_available(profile(capabilities(startup(session(State)))), B), _ => false ]).

def ui.preference_set :: app_state -> preference_change -> app_state.
ui.preference_set(State, C) :=
    P is prefs(ui(State)),
    ui.with_prefs(State,
        case(C, [ Theme(V) => preferences.with_theme(P, V)
                , Density(V) => preferences.with_density(P, V)
                , UiScale(V) => preferences.with_ui_scale(P, V)
                , ShowStatusBar(V) => preferences.with_show_status_bar(P, V)
                , ShowToolStrip(V) => preferences.with_show_tool_strip(P, V)
                , GpuBackend(V) => preferences.with_gpu_backend(P, V)
                , ToolDefault(K, V) => preferences.with_tool_defaults(P, map.insert(tool_defaults(P), K, V))
                , ReducedMotion(V) => preferences.with_reduced_motion(P, V)
                , Viewport(V) => preferences.with_viewport(P, V)
                , Input(V) => preferences.with_input(P, V)
                , Tooltips(V) => preferences.with_tooltips(P, V)
                , Extra(W, K, V) => preferences.with_extras(P, ui.extras_set(extras(P), W, K, V)) ])).

def ui.extras_set :: map(workspace_id, map(str, str)) -> workspace_id -> str -> option(str) -> map(workspace_id, map(str, str)).
ui.extras_set(E, W, K, V) :=
    case(V, [ None() => map.insert(E, W, map.remove(map.get_or(E, W, map.empty()), K))
            , Some(X) => map.insert(E, W, map.insert(map.get_or(E, W, map.empty()), K, X)) ]).
```

### cmd:prefs.reset — Reset a preference scope

- **Satisfies:** REQ-UI-101
- **Gating:** REQ-UI-101, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ scope: PrefScope }`
- **Result:** the scope restored to the values of `Preferences::default()` (types.md §2.1). The groups are: `Appearance` = `theme`, `density`, `ui_scale`, `show_status_bar`, `show_tool_strip`, `reduced_motion`, `tooltips`; `Layout` = `active_workspace`, `user_workspaces`, `builtin_layouts`, `extras`; `Keymap` = `keymap`; `Tools` = `tool_defaults`, `viewport` (with its per-workspace `layouts`), `input`; `Platform` = `gpu_backend`; `All` = every field, `recent` included
- **Errors:** none
- **Undo:** none
- **Surfaces:** `ui:menu.settings.reset_layouts`, `ui:menu.settings.reset_preferences`; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.preferences_reset(State, Scope), none(), [])` | `REQ-UI-101` |

`ui.preferences_reset(State, S)` is `State` with every field of the group `S` names set to its value in `Preferences::default()` (types.md §2.1), the groups being those of the Result text.


```noema ui.cmd.prefs_reset
def ui.preferences_reset :: app_state -> pref_scope -> app_state.
ui.preferences_reset(State, Scope) :=
    P is prefs(ui(State)),
    D is preferences.default,
    ui.with_prefs(State,
        case(Scope, [ All() => D
                    , Group(G) => ui.group_reset(P, D, G) ])).

def ui.group_reset :: preferences -> preferences -> pref_group -> preferences.
ui.group_reset(P, D, G) :=
    case(G, [ Appearance() =>
                  preferences.with_reduced_motion(preferences.with_show_tool_strip(preferences.with_show_status_bar(
                      preferences.with_tooltips(preferences.with_ui_scale(preferences.with_density(preferences.with_theme(P, theme(D)), density(D)), ui_scale(D)),
                      tooltips(D)),
                      show_status_bar(D)), show_tool_strip(D)), reduced_motion(D))
            , Layout() =>
                  preferences.with_extras(preferences.with_builtin_layouts(preferences.with_user_workspaces(preferences.with_active_workspace(P, active_workspace(D)),
                      user_workspaces(D)), builtin_layouts(D)), extras(D))
            , Keymap() => preferences.with_keymap(P, keymap(D))
            , Tools() => preferences.with_input(preferences.with_viewport(preferences.with_tool_defaults(P, tool_defaults(D)), viewport(D)), input(D))
            , Platform() => preferences.with_gpu_backend(P, gpu_backend(D)) ]).
```

### cmd:prefs.keymap_bind — Bind or unbind a chord

- **Satisfies:** REQ-UI-023, REQ-UI-101
- **Gating:** REQ-UI-023, REQ-UI-101, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ command: CommandRef, args: KeymapArgs, chord: Option<Chord>, unbind: bool, replace: bool, profile: KeymapProfile, context: KeymapContext }` (`args` defaults to empty and is the Arguments column of shortcuts/index.md §5; `replace` defaults to `false`; `context` defaults to `Global`, names the context of focus-and-keyboard.md §4.1, and an unbind removes the binding of that context only). With `unbind: false`, `chord` must be `Some` and the command is bound to it as one more chord of the command (a command may have several chords, shortcuts/index.md §2.1); a chord already bound to another command in the context is refused unless `replace` is `true`. With `unbind: true` the request stores one `KeymapUnbind`: `chord: None` removes every chord of the command (with the same `args`) in the context, and `chord: Some(c)` removes only the entry at (`c`, context), so one chord of several can be named (shortcuts/index.md §2.1 and §2.3, AC-PXL-702.3). `unbind: true` with `replace` set, and `unbind: false` with `chord: None`, are refused with `err:prefs.value_out_of_range`. Reset to the profile's defaults is `cmd:prefs.reset` with scope `keymap`, section 4
- **Result:** the `Keymap` of the profile after the fold of shortcuts/index.md §2.3
- **Errors:** `err:prefs.chord_reserved`, `err:prefs.chord_conflict`, `err:prefs.unknown_command`, `err:keymap.unsupported_key` (a chord names a key that is not in the key-name table of shortcuts/index.md section 1; PXL owns the `keymap` namespace, rulings-r1 R7.8), `err:prefs.value_out_of_range`
- **Undo:** none
- **Surfaces:** Keyboard shortcuts dialog (`ui:menu.settings.keymap` (via the form, panel or submenu it opens)); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(Unbind and Replace) or ((\+ Unbind) and Chord == None())` | `err:prefs.value_out_of_range` | `REQ-UI-023`, `REQ-UI-101`, `AC-UI-100.2` |
| 2 | `(\+ Unbind) and ui.chord_reserved(Chord, Profile, Context)` | `err:prefs.chord_reserved` | `REQ-UI-023`, `AC-UI-100.2` |
| 3 | `(\+ Unbind) and ui.chord_bound_to_other(State, Profile, Context, Command, Chord) and (\+ Replace)` | `err:prefs.chord_conflict` | `REQ-UI-023`, `INV-UI-009`, `AC-UI-100.2` |
| 4 | `ui.command_unknown(Command)` | `err:prefs.unknown_command` | `REQ-UI-023`, `AC-UI-100.2` |
| 5 | `ui.key_unsupported(Chord)` | `err:keymap.unsupported_key` | `REQ-UI-023`, `AC-UI-100.2` |
| 6 | `true` | `ok(ui.keymap_folded(State, Profile, Command, Args, Chord, Unbind, Context), ui.keymap_of(ui.keymap_folded(State, Profile, Command, Args, Chord, Unbind, Context), Profile), [])` | `REQ-UI-023` |

`ui.chord_reserved(C, P, X)` is true when chord `C` is `Some` and the browser reserves it on this host with no alternative in profile `P` (menus-predicates.md §4.2). `ui.chord_bound_to_other(State, P, X, Cmd, C)` is true when chord `C` is bound in profile `P` and context `X` to a command other than `Cmd` (INV-UI-009). `ui.command_unknown(Cmd)` is true when `Cmd` is not in the command registry. `ui.key_unsupported(C)` is true when `C` is `Some` and its key is not in the key-name table of shortcuts/index.md section 1. `ui.keymap_folded(State, P, Cmd, Args, C, Unbind, X)` is `State` with the `Keymap` of `P` folded with the binding or the unbinding of shortcuts/index.md §2.3. `ui.keymap_of(State, P)` is the `Keymap` of profile `P`.

Note on row 1: the Errors field lists `err:prefs.value_out_of_range` because the Result and Payload text refuse these two cases with it (derived, see the review ledger).

### cmd:prefs.recent_add — Record a recent file

- **Satisfies:** REQ-UI-101
- **Gating:** REQ-UI-101, REQ-UI-100
- **Effects:** none
- **Limits:** limit.ui_shell_recent_display_name_bytes_max, limit.ui_shell_recent_max
- **Payload:** `{ entry: RecentEntry }`
- **Result:** the entry moved to the front; the list truncated to `ShellLimits::RECENT_MAX`. An entry with the same `locator` is replaced, not duplicated
- **Errors:** `err:prefs.value_out_of_range` (the `locator` is not one of the three forms of types.md §4 `RecentEntry`, or `display_name` is over 128 bytes)
- **Undo:** none
- **Surfaces:** shell only, on project open and save; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ui.recent_locator_invalid(Entry) or str.byte_len(display_name(Entry)) > limit.ui_shell_recent_display_name_bytes_max` | `err:prefs.value_out_of_range` | `REQ-UI-101`, `AC-UI-100.2` |
| 2 | `true` | `ok(ui.recent_added(State, Entry), none(), [])` | `REQ-UI-101` |

`ui.recent_locator_invalid(E)` is true when `locator(E)` is not one of the three forms of types.md §4 (`native:<key>`, `opfs:<name>`, `handle:<token>`). `ui.recent_added(State, E)` is `State` with `E` moved to the front of `recent`, an entry with the same `locator` replaced, and the list truncated to `ShellLimits::RECENT_MAX`.


```noema ui.cmd.recent_add
def ui.recent_locator_invalid :: recent_entry -> bool.
ui.recent_locator_invalid(E) :=
    \+ ( ui.has_prefix(locator(E), "native:") or ui.has_prefix(locator(E), "opfs:") or ui.has_prefix(locator(E), "handle:") ).

def ui.has_prefix :: str -> str -> bool.
ui.has_prefix(S, Prefix) := str.byte_len(S) >= str.byte_len(Prefix) and ui.prefix_from(S, Prefix, 0).

def ui.prefix_from :: str -> str -> int -> bool.
ui.prefix_from(S, Prefix, I) :=
    ( I >= str.byte_len(Prefix) -> true
    ; str.byte_at(S, I) == str.byte_at(Prefix, I) -> ui.prefix_from(S, Prefix, I + 1)
    ; false ).

def ui.recent_without :: array(recent_entry) -> str -> int -> array(recent_entry) -> array(recent_entry).
ui.recent_without(Rs, Locator, I, Acc) :=
    ( I >= array.len(Rs) -> Acc
    ; locator(array.at(Rs, I)) == Locator -> ui.recent_without(Rs, Locator, I + 1, Acc)
    ; ui.recent_without(Rs, Locator, I + 1, array.push(Acc, array.at(Rs, I))) ).

def ui.recent_front :: recent_entry -> array(recent_entry) -> array(recent_entry).
ui.recent_front(E, Rs) :=
    N is ( array.len(Rs) + 1 > limit.ui_shell_recent_max -> limit.ui_shell_recent_max ; array.len(Rs) + 1 ),
    array.tabulate(N, I, ( I == 0 -> E ; array.at(Rs, I - 1) )).

def ui.recent_added :: app_state -> recent_entry -> app_state.
ui.recent_added(State, E) :=
    P is prefs(ui(State)),
    ui.with_prefs(State, preferences.with_recent(P, ui.recent_front(E, ui.recent_without(recent(P), locator(E), 0, array.empty())))).
```

### cmd:prefs.recent_clear — Clear recent files

- **Satisfies:** REQ-UI-101
- **Gating:** REQ-UI-101, REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** none
- **Result:** `Preferences::recent` emptied
- **Errors:** none
- **Undo:** none
- **Surfaces:** File › Open Recent › Clear list; MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.recent_cleared(State), none(), [])` | `REQ-UI-101` |

`ui.recent_cleared(State)` is `State` with `Preferences::recent` emptied.

## 5. Queries

The functions that answer every `qry:ui.*` query are in the `ui_queries` module of `eidovra-core` (view-models.md §1, ADR-0022); `query` calls them directly, so no core-to-view dependency exists.

Every query is submitted as `QueryEnvelope { actor, request }` (contracts §4, rulings-r1 R2.2). The core authorizes the envelope as data
before it answers, so an actor without the read grant of SEC `capabilities.md` §9 for UI state receives `err:permission.denied` and
nothing else. The shell defines no grants of its own; it names the grants of `security/capabilities.md` §9 (UI grants) that each of its
queries and commands needs:

| Identifier family | Read grant (queries) | Write grant (commands) |
|---|---|---|
| `qry:ui.*`, `cmd:ui.*` (including `cmd:ui.export_pick_destination`, `cmd:ui.export_pick_answer`, `cmd:ui.export_cancel` and `cmd:ui.sampler_pause`) | `Read(ui)` | `Write(ui)` |
| `qry:workspace.*`, `cmd:workspace.*` | `Read(workspace)` | `Write(workspace)` |
| `qry:panel.list`, `cmd:panel.*` | `Read(panel)` | `Write(panel)` |
| `qry:prefs.get`, `cmd:prefs.*` | `Read(prefs)` | `Write(prefs)` |

Profiles that hold them (capabilities.md §9): the `Host` and `Human` actors hold all of them as base rights; `author`, `exporter` and
`bridge` hold all of the reads and writes of the table; `reviewer` holds the four reads and no write. A shell command submitted by an
actor without its write grant is refused with `err:permission.denied` before any other check (rulings-r1 R2.3).

### type:UiQuery — Payload enum of the `ui` namespace

- **Owner:** UI

One variant per `qry:ui.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum UiQuery {
    PaletteSearch { query: String, limit: u32 },
    MenuState { menu: MenuId },
    MenuContext,
    StatusBar,
    Notifications { now: Timestamp },
    Modal,
    CanvasCursor,
    Keymap { profile: KeymapProfile },
    HelpText { id: u32 },                                    // WG-6857, ADR-1553: `help.md` section 8
}
```

### qry:ui.palette_search — Search commands

- **Satisfies:** REQ-UI-061, REQ-UI-062
- **Gating:** REQ-UI-061, REQ-UI-062
- **Limits:** none
- **Parameters:** `{ query: String, limit: u32, scope: PaletteScope, kinds: Vec<SearchKind> }`. `query` is at most 256 bytes; `limit` defaults to 50 and is clamped to 1 to 200 by the decision table; `scope` defaults to `Commands`; an empty `kinds` means every kind of the scope (scope `Commands` allows only `Command`; `Project` allows every kind; `ActiveDocument` allows `Layer`, `Tag`, `Node`, `SceneObject`, `Bone`, `Asset`)
- **Result:** `PaletteResults` (types.md §6) of typed rows (`kind`, `id`, `label`, `path`, the optional command entry, `score`, `matched`) ordered by ADR-0971: descending `score`, then ascending `id`
- **Errors:** none (an empty query lists the recent commands first)
- **Answered by:** `ui_queries::palette_search` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.palette_results(State, Query, ui.clamped_limit(Limit), Scope, Kinds))` | `REQ-UI-061`, `REQ-UI-062`, `REQ-UI-2206` |

`ui.palette_results(State, Q, N, Scope, Kinds)` is the `PaletteResults` of types.md §6 for query `Q`, at most `N` results of the kinds allowed by `Scope` and chosen by `Kinds`, ordered by ADR-0971 (for `Scope = Commands` it is the command-only result that existed before the scopes); for an empty `Q` the recent commands come first (AC-UI-062.2). `ui.clamped_limit(L)` is `L` clamped to the range 1 to 200: a limit of 0 gives 1, and a limit above 200 gives 200, so the query never refuses a limit.

### qry:ui.menu_state — Menu rows and their states

- **Satisfies:** REQ-UI-021, REQ-UI-022, REQ-UI-027
- **Gating:** REQ-UI-021, REQ-UI-022, REQ-UI-027
- **Limits:** none
- **Parameters:** `{ menu: MenuId }` (one of the <!--n:variants:MenuId-->18 top-level menus listed in menus-file-edit-view-image-layer-select.md §1)
- **Result:** `Vector<MenuItemState>` in menu order (types.md §5)
- **Errors:** `err:ui.unknown_menu`
- **Answered by:** `ui_queries::menu_state` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.is_menu(Menu)` | `err:ui.unknown_menu` | `REQ-UI-021`, `REQ-UI-022` |
| 2 | `true` | `ok(ui.menu_rows(State, Menu))` | `REQ-UI-022`, `REQ-UI-027` |

`ui.is_menu(M)` is true when `M` is one of the <!--n:variants:MenuId-->18 top-level menus of menus-file-edit-view-image-layer-select.md §1. `ui.menu_rows(State, M)` is the `Vector<MenuItemState>` of menu `M` in menu order, each row with its state (types.md §5).

### qry:ui.menu_context — The menu context of the current state

- **Satisfies:** REQ-UI-021
- **Gating:** REQ-UI-021
- **Limits:** none
- **Parameters:** none
- **Result:** `MenuContext` (view-models.md §3)
- **Errors:** none
- **Answered by:** `ui_queries::derive_menu_context` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.menu_context_of(State))` | `REQ-UI-021` |

`ui.menu_context_of(State)` is the `MenuContext` derived from `State` (view-models.md §3).

### qry:ui.status_bar — Status bar contents

- **Satisfies:** REQ-UI-122
- **Gating:** REQ-UI-122
- **Limits:** none
- **Parameters:** none
- **Result:** `StatusBarModel` (types.md §7)
- **Errors:** none
- **Answered by:** `ui_queries::status_bar_model` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.status_bar_model(State))` | `REQ-UI-122` |

`ui.status_bar_model(State)` is the `StatusBarModel` of types.md §7 computed from `State`; its texts are the text table `ui:statusbar.app` of panel-registry.md §2.

### qry:ui.notifications — Visible notifications

- **Satisfies:** REQ-UI-081, REQ-UI-080
- **Gating:** REQ-UI-081, REQ-UI-080
- **Limits:** none
- **Parameters:** `{ now: Timestamp }` (the explicit time of ADR-0972)
- **Result:** `Vector<Notification>` visible at `now`, oldest first, at most 4 shown
- **Errors:** none
- **Answered by:** `ui_queries::visible_notifications` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.visible_at(State, Now))` | `REQ-UI-081`, `REQ-UI-080` |

`ui.visible_at(State, T)` is the `Vector<Notification>` of the notifications visible at `T`, oldest first and at most `ShellLimits::TOAST_MAX_VISIBLE` (4), placed as dialogs-notifications-progress.md §2.3 states.

### qry:ui.modal — Open modal stack

- **Satisfies:** REQ-UI-070
- **Gating:** REQ-UI-070
- **Limits:** none
- **Parameters:** none
- **Result:** `Vector<ModalState>`, bottom of the stack first
- **Errors:** none
- **Answered by:** `ui_queries::modal_stack` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(modals(ui(State)))` | `REQ-UI-070` |

### qry:ui.canvas_cursor — Keyboard canvas cursor of the focused viewport

- **Satisfies:** REQ-UI-091, REQ-UI-093
- **Gating:** REQ-UI-091, REQ-UI-093
- **Limits:** none
- **Parameters:** none
- **Result:** `Option<CanvasCursor>` (types.md §1) of the viewport that holds `FocusRegion::Panel` or `FocusRegion::Document`; `None` when no viewport is focused or the cursor is off. The viewport owner's cursor movement rules are in accessibility/keyboard-focus.md §3
- **Errors:** none
- **Answered by:** `ui_queries::canvas_cursor_of` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.viewport_focused(State)` | `ok(None())` | `REQ-UI-091` |
| 2 | `true` | `ok(map.find(canvas_cursor(ui(State)), ui.focused_viewport(State)))` | `REQ-UI-093` |

`ui.viewport_focused(State)` is true when `focus(ui(State))` is `FocusRegion::Panel` or `FocusRegion::Document` and that region holds a viewport. `ui.focused_viewport(State)` is the `PanelId` of that viewport. `map.get(M, K)` is `Some(V)` when `K` is a key of `M` with value `V`, and `None()` otherwise (the forms document, section 8).

### qry:ui.keymap — Bindings of a profile

- **Satisfies:** REQ-UI-023
- **Gating:** REQ-UI-023
- **Limits:** none
- **Parameters:** `{ profile: KeymapProfile }`
- **Result:** `Vector<KeyBinding>` (types.md §3) with `BindingSource` of each row
- **Errors:** none
- **Answered by:** `ui_queries::keymap_bindings` in `eidovra-core` (ADR-0022 item 2); `query` calls it, and no `eidovra-view` function is on the query path.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.keymap_rows(State, Profile))` | `REQ-UI-023` |

`ui.keymap_rows(State, P)` is the `Vector<KeyBinding>` of the `Keymap` of profile `P`, each row with its `BindingSource` (types.md §3).

### type:WorkspaceQuery — Payload enum of the `workspace` namespace

- **Owner:** UI

One variant per `qry:workspace.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum WorkspaceQuery {
    List,
    Current,
    Get { workspace: WorkspaceId },
}
```

### qry:workspace.list — Workspaces

- **Satisfies:** REQ-UI-051, REQ-UI-052
- **Gating:** REQ-UI-051, REQ-UI-052
- **Limits:** none
- **Parameters:** none
- **Result:** `Vector<WorkspaceSummary>` (types.md §8), built-in first, then user presets in name order
- **Errors:** none

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.workspace_summaries(State))` | `REQ-UI-051`, `REQ-UI-052` |

`ui.workspace_summaries(State)` is the list of `WorkspaceSummary` (types.md §8) of the built-in workspaces, in their order, followed by the user presets in name order.

### qry:workspace.current — The active workspace

- **Satisfies:** REQ-UI-051
- **Gating:** REQ-UI-051
- **Limits:** none
- **Parameters:** none
- **Result:** `WorkspaceSummary` (types.md §8) of `UiState::workspace`
- **Errors:** none

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.summary_of(State, workspace(ui(State))))` | `REQ-UI-051` |

`ui.summary_of(State, W)` is the `WorkspaceSummary` of workspace `W` (types.md §8).

### qry:workspace.get — One workspace layout

- **Satisfies:** REQ-UI-052
- **Gating:** REQ-UI-052
- **Limits:** none
- **Parameters:** `{ workspace: WorkspaceId }`
- **Result:** `WorkspaceLayout` (workspaces-presets.md §1), with `state` the `WorkspaceState` of the workspace (`Default`, `Customised` or `Invalid`)
- **Errors:** `err:workspace.unknown`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.workspace_known(State, Workspace)` | `err:workspace.unknown` | `REQ-UI-052` |
| 2 | `true` | `ok(ui.layout_of(State, Workspace))` | `REQ-UI-052` |

`ui.workspace_known` is the function of cmd:workspace.activate. `ui.layout_of(State, W)` is the `WorkspaceLayout` of workspace `W` (workspaces-presets.md §1), its tree being the entry of `W` in `layouts(ui(State))` and its `state` being `ui.workspace_layout_state(State, W)` (workspaces-presets.md §1: `Customised` when `W` has an entry in `builtin_layouts` or is a user workspace, else `Default`).

### type:PanelQuery — Payload enum of the `panel` namespace

- **Owner:** UI

One variant per `qry:panel.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PanelQuery {
    List,
}
```

### qry:panel.list — Panel descriptors and open state

- **Satisfies:** REQ-UI-120, REQ-UI-121
- **Gating:** REQ-UI-120, REQ-UI-121
- **Limits:** none
- **Parameters:** none
- **Result:** `Vector<(PanelDescriptor, open: bool)>` for the 63 rows of panel-registry.md §1
- **Errors:** none

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.panel_rows(State))` | `REQ-UI-120`, `REQ-UI-121` |

`ui.panel_rows(State)` is the list of the 63 rows of panel-registry.md §1, each a `PanelDescriptor` with its `open` flag in the active workspace.

### type:PrefsQuery — Payload enum of the `prefs` namespace

- **Owner:** UI

One variant per `qry:prefs.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PrefsQuery {
    Get,
}
```

### qry:prefs.get — Preferences

- **Satisfies:** REQ-UI-101
- **Gating:** REQ-UI-101
- **Limits:** none
- **Parameters:** none
- **Result:** `Preferences` (types.md §2)
- **Errors:** none

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(preferences(State))` | `REQ-UI-101` |

`preferences(State)` is the `Preferences` value of the application state (types.md §2).

## 5a. Export and sampler commands in the `ui` namespace

The export write flow of panels/export-settings.md and the sampler control of panels/performance-profiling.md use the three commands
below. They are `ui` commands because the shell holds the state they change (types.md §1).


```noema ui.cmd.recent_clear
def ui.recent_cleared :: app_state -> app_state.
ui.recent_cleared(State) := ui.with_prefs(State, preferences.with_recent(prefs(ui(State)), array.empty())).
```

### cmd:ui.export_pick_destination — Ask for an export destination

- **Satisfies:** REQ-UI-100, REQ-UI-101
- **Gating:** REQ-UI-100, REQ-UI-101
- **Effects:** eff:PickFile
- **Limits:** none
- **Payload:** `{ request_hash: ContentHash }` (the hash of the compiled package the export will write)
- **Result:** `UiState::pending_export` set to `Some(PendingExport { request_hash, request_id, destination: None })`; the result is
  `Effect::PickFile(FilePickRequest { purpose: export directory, request_id })`. A pick replaces an earlier pending export. The
  picker's answer arrives as `cmd:ui.export_pick_answer`, which stores `destination`
- **Errors:** none
- **Undo:** none
- **Surfaces:** `ui:panel.export_settings` Write control (panels/export-settings.md); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.export_pending(State, RequestHash), none(), [PickFile("export directory", ui.pick_request_id(State, RequestHash))])` | `REQ-UI-100`, `REQ-UI-101` |

`ui.export_pending(State, H)` is `State` with `pending_export` set to `Some(PendingExport { request_hash: H, request_id: ui.pick_request_id(State, H), destination: None })`, replacing an earlier pending export. The pick request itself does not test containment, and nothing is refused here. The picker's answer is tested by `cmd:ui.export_pick_answer`, which refuses a destination outside SEC's filesystem scope with `err:permission.path_refused`. The export write that uses the stored destination (panels/export-settings.md, `cmd:export.write`) refuses a destination that SEC's filesystem scope refuses with the same code (rule F-SEC-08, security/filesystem-scope.md); the shell then shows that code's notification (section 6) and clears `pending_export` as `cmd:ui.export_cancel` does. That refusal is an error of the export write, not of this command. `ui.pick_request_id(State, H)` is the `EffectId` of the `PickFile` effect of this command, derived from the command id and the index of the effect (contracts section 5); it is the `request_id` of types.md §1 `PendingExport`. The `PickFile` head carries the flattened payload of `FilePickRequest`: the purpose as the string `"export directory"` and the request id.

### cmd:ui.export_pick_answer — Store the destination that the picker returned

- **Satisfies:** REQ-UI-100, REQ-UI-101
- **Gating:** REQ-UI-100, REQ-UI-101
- **Effects:** none
- **Limits:** none
- **Payload:** `{ request_id: u64, destination: SmolStr }` (`request_id` is the id of the `Effect::PickFile` that `cmd:ui.export_pick_destination` requested; `destination` is the opaque locator that the picker returned, types.md §1 `PendingExport`)
- **Result:** `UiState::pending_export` with `destination` set to the answer, when the pending export holds the request id; otherwise nothing changes
- **Errors:** `err:permission.path_refused` (SEC, rulings-r1 R7.3), reported when the destination is outside SEC's filesystem scope: the destination is not stored, and the notification of section 6 is posted. The shell then clears `pending_export` as `cmd:ui.export_cancel` does; that clearing is the shell's reaction to the code and is not a state change of this command. The export write refuses a destination that the same scope refuses (rule F-SEC-08, security/filesystem-scope.md; `cmd:export.write`).
- **Undo:** none
- **Surfaces:** the boundary, when the picker completes the `Effect::PickFile` of `cmd:ui.export_pick_destination` (panels/export-settings.md); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ui.pending_export_has_request(State, RequestId)` | `ok(State, none(), [])` | `REQ-UI-100` |
| 2 | `ui.outside_export_scope(Destination)` | `err:permission.path_refused` | `REQ-UI-100`, `REQ-UI-101` |
| 3 | `true` | `ok(ui.export_destination_set(State, Destination), none(), [])` | `REQ-UI-100`, `REQ-UI-101` |

`ui.pending_export_has_request(S, R)` is true when `pending_export` of `S` is `Some` and its `request_id` is `R`. An answer for any other request id, for example one that arrives after `cmd:ui.export_cancel`, changes nothing (row 1). `ui.outside_export_scope(D)` is true when the destination `D` is outside SEC's filesystem scope (security/filesystem-scope.md). `ui.export_destination_set(S, D)` is `State` with `destination` of `pending_export` set to `Some(D)` and every other field unchanged.

### cmd:ui.export_cancel — Discard the pending export destination

- **Satisfies:** REQ-UI-100
- **Gating:** REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** none
- **Result:** `UiState::pending_export` set to `None`; a no-op when nothing is pending
- **Errors:** none
- **Undo:** none
- **Surfaces:** Cancel control of the export confirmation (panels/export-settings.md); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.export_cleared(State), none(), [])` | `REQ-UI-100` |

`ui.export_cleared(State)` is `State` with `pending_export` set to `None()`; when nothing was pending it is `State` unchanged.

### cmd:ui.sampler_pause — Pause or resume the frame sampler

- **Satisfies:** REQ-UI-100
- **Gating:** REQ-UI-100
- **Effects:** none
- **Limits:** none
- **Payload:** `{ paused: bool }`
- **Result:** `UiState::sampler_paused` set; the boundary sampler reads it and stops recording frames while it is `true`
- **Errors:** none
- **Undo:** none
- **Surfaces:** Pause and Resume sampler controls of `ui:panel.performance` (panels/performance-profiling.md); MCP and CLI generated

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ui.sampler_set(State, Paused), none(), [])` | `REQ-UI-100` |

`ui.sampler_set(State, P)` is `State` with `sampler_paused` set to `P`.


```noema ui.cmd.sampler
def ui.sampler_set :: app_state -> bool -> app_state.
ui.sampler_set(State, P) := app_state.with_ui(State, ui_state.with_sampler_paused(ui(State), P)).
```

## 6. Error codes

The error codes of the shell (section 6) and the command summary (section 7) are in [commands-errors.md](commands-errors.md), a continuation of this file with its section numbers unchanged: a citation of `commands-queries.md` section 6 or 7 names that file.
