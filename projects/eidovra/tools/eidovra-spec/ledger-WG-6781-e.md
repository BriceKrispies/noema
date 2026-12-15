# Ledger WG-6781 (agent E): the window roots, the modal view and the New project, New sprite and layer routes

Each row is a point the specification does not state, or states in prose only, that the blocks of this change had to take a position on. "R2" and "R3" are the coordinator's decisions of WG-6781. Rows that are hard to reverse are under "Questions for the coordinator".

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Window state (R2) | `AppWindow { app, transient, replica }` is the state the roots `app.init`, `app.step` and `app.view` take; `app(W)` is the `AppState` that every other function takes | R2; runtime.md section 2.2 (prose added) |
| 2 | Form drafts (R2) | `UiTransient.form: OrdMap<u32, FormValue>`; `FormValue` is `Text(String)` or `Number(i64)`; a draft is read with `app.form_text` and `app.form_int`, which give the default when no draft exists | R2; view-models.md section 6 |
| 3 | Form drafts cleared (R2) | the whole `form` map is emptied when the id of the top modal changes (a modal opens or closes), in `app.window_after` | R2 ("cleared when a modal closes or opens") |
| 4 | Drafts of non-modal ids | `TextChanged` and `NumberChanged` keep a draft only for ids 50000 to 50099; the layer sheet Name (20200) is not kept | the form map is the draft of the open modal's fields (R2); row 14 below |
| 5 | Replica of `app.init` (R2) | `None()`; the host's `Started(Entropy)` event sets it to `Some(ReplicaId(1 + Entropy rem (2^63 - 1)))`, which lies in `1 ..= 2^63-1` (ADR-0201); the constant `ReplicaId(1)` is removed | decided by the owner (S1, question 1) |
| 6 | Modal view placement (R2 brief) | `view.modals(Win, W, H)` is appended after `view.nodes` in `app.view`, so it is drawn last over the menu bar; `view.nodes` itself is unchanged and takes `AppState` | brief item 2 |
| 7 | Scrim | `view.scrim = Color(0, 0, 0, 102)`: 40 % black, the alpha `102` of `255` rounded from 0.4 | dialogs-notifications-progress.md section 1.3 ("40 % black (DS scrim token)"); the DS token is not in design-system/color.md (question 3) |
| 8 | Modal widths and centring | width by kind from dialogs-notifications-progress.md section 1.3 (all 13 kinds); centred on the work area `shell.work_y`, `shell.work_h`; height is the content height, capped at 4/5 of the work area | section 1.3 |
| 9 | Modal height and rows | title row, rows `panel.field_h` high with `ds.space.s` between them, button row `ds.control_slot_h` high; `NewProject` has one row, the sprite form five (name, width, height, colour mode, background); other kinds none | section 1.3 (content height) and the controls of the brief |
| 10 | Modal of another kind | the title "Dialog" and one button "Cancel" (id 50090) that closes with `Cancel`; the only way out of a modal with no controls, since Escape is not a `std.app` event | the spec draws no content for the other 11 kinds; without a button the window would be stuck (question 4) |
| 11 | Event ids of the modal controls | see the table below; `FormValue` keys 50020 and 50021 hold the colour mode and background drafts (not controls) | brief item 2; extends WG-6736 Q1 (its ids are 1000 to 17999, 20000 to 20203 and `1000000 + 1000 r + c`; 50000 to 50099 is outside all of them) |
| 12 | Colour mode and background toggles | a `Click` of 50013 to 50017 sets the draft 50020 (0 RGBA, 1 Grayscale, 2 Indexed) or 50021 (0 Transparent, 1 Background colour) and submits nothing; the `Selected` flag of each toggle is read from that draft | brief item 2 (toggle buttons); `FormValue` has no bool variant |
| 13 | Pixel ratio | not on the form; the command gets `PixelRatio(1, 1)` | SCN-04 step 3 names "pixel ratio" in the new-sprite form, the brief's form does not; 1:1 is the default of `PixelRatio` (structure/types.md) (question 5) |
| 14 | Layer sheet Name 20200 | not routed: its text commits on Enter, on focus loss and on Tab (common.md section 4.3); `std.app` has no focus-loss or Enter event, and a click elsewhere is not stated as the commit | brief item 1 (route only if the text states the moment; it does not) |
| 15 | Layer `+` (20000) command | `cmd:layer.create` of the active sprite (`view.open_document`, `view.active_sprite`), kind `Image`, placement `Root { above: view.active_layer }`, flags visible only, opacity 255, blend `Normal`; with no active sprite nothing is submitted | layer-hierarchy.md section 7 ("New layer above the selection", `cmd:layer.create`); structure/layers.md `layer.create` semantics (flags, opacity, blend) |
| 16 | Layer `+` name | `Layer N`, N = `layer.count` + 1 | brief item 1 (none stated for the `+` button; `Layer N` is the import default of ase-chunks.md) |
| 17 | Layer `+` placement with a nested active layer | `Root { above: active }` is passed even when the active layer is in a group; the command then refuses with `err:layer.invalid_placement` (the table's row 5 or its placement check) | the spec states only "above the selection"; a group-aware placement needs the group id (question 6) |
| 18 | "Active project" (R3) | `ws.pixel_edit.active_project` (the project named by the branch of the active document); with no active document, the first id of `open_projects` in ascending order (the `OrdSet` image of `kernel images`); with none, `err:validate.project_not_open` | R3 names the rule and asks for a reading; the spec uses "the active project" without defining it (window-and-chrome.md section 2 title, `menus-file-edit...` section 1 `project_open`) |
| 19 | New sprite, active document | submits `cmd:ui.modal_close` (Confirm) then `cmd:sprite.create` in the active document | R3 |
| 20 | New sprite, no document | submits `cmd:ui.modal_close` (Confirm), `cmd:document.create` (name = the name draft as `DocumentName`, kind `Sprite`, description `""`, in the active project), `cmd:document.activate` of the new id (`document.new_id(S, Replica)`, the id the table's Result names), `cmd:sprite.create` in it | R3 |
| 21 | Chain semantics | each command is applied to the state the previous one returned; effects are concatenated in order; the first `Err` leaves the window as it was before the step and writes `LogWrite(code)` | R3; runtime.md section 2.2 (`app.after_window`) |
| 22 | New project submit order | `cmd:project.new` (name = the Name draft, default `Project`) and then `cmd:ui.modal_close` (Confirm), as the brief orders it; a failed `project.new` leaves the form open | brief item 1 |
| 23 | Sprite form defaults | name `Sprite`, width and height 32, colour mode RGBA, background Transparent (`None`) | no default is stated for the New sprite form: a grep of `spec/editor/pixel-editor` finds none; the brief names these defaults |
| 24 | Document name | the sprite name draft (50010) is the document name too; default `Sprite` | R3 ("the sprite name as a DocumentName") |
| 25 | Background colour | `Some(background(colour(session)))`, the session background colour as the `PixelValue` of `ColorState` (colour.md section 1), unconverted | `sprite.create` says the boundary converts a session colour to the mode, which the window cannot do; a mismatch is refused by `sprite.create` (question 2) |
| 26 | Modal close outcome | the submit buttons close with `Confirm`, the Cancel buttons and dismiss with `Cancel` | ModalOutcome (types.md section 4) |
| 27 | Menu row 1002 | `ParameterForm(CommandRef("sprite.create"))` opened by `cmd:ui.modal_open` in `menu.route`; the row's enabled state is unchanged | menus-file-edit-view-image-layer-select.md section 1 (`cmd:sprite.create (form)`); supersedes the "not routed" part of WG-6739 row 19 for this command |
| 28 | Click while a modal is open | routed to the top modal only (`app.modal_click`); workspace controls and `+` are inert | dialogs-notifications-progress.md section 1.1 ("only the top modal is interactive") |
| 29 | `TextChanged` and `NumberChanged` | set the draft and submit no command (supersedes row 7 of WG-6739 for ids 50000 to 50099) | R2 |
| 30 | `Started(Entropy)` event | a last constructor `Started(u64)` of `std.app.Event`, delivered once before any other event and before the first frame; it submits no command and only sets the replica. It is added to `tools/eidovra-spec/std-ui-types.txt` so the translation sees it; the Noema standard library must print it too (question 1) | owner's decision S1 (host-supplied entropy recorded in the trace); runtime.md section 2.2 (prose of the event list) |
| 31 | Replica formula | `ReplicaId(1 + E rem 9223372036854775807)` with `E` the `u64` of `Started`; `rem` is the operator of the expression table (mechanical-forms section 1, precedence 400); the value is in `1 ..= 2^63-1` | ADR-0201 (`1 ..= 2^63-1`); the owner's formula |
| 32 | Replica absent (`None`) | a create route (`cmd:project.new`, `cmd:document.create`, `cmd:sprite.create`, `cmd:layer.create`) is refused with `err:app.replica_missing` before any command runs, through `app.after_window` (`LogWrite`); the window state is unchanged. Each entry point checks it first (`app.has_replica`), and `app.replica_value` is `unreachable("app.replica_unset")` after that check | owner's decision (replica from the host); runtime.md section 2.2 rejection rule (`Err` leaves the state untouched) |
| 33 | Code `err:app.replica_missing` | a row of the app error table (commands.md section 4.1, no details); the block writes the `Err` string without the `err:` prefix, as the blocks already do for `validate.project_not_open` and `sim.limit_exceeded` | error codes are declared where `err:app.*` codes are; the prefix convention of the existing blocks; AC-ARCH-072.2 and TEST-ARCH-171 name it (specval AC-VER-023.4) |
| 34 | Envelope builder | `app.envelope(W, Now, Command)` is `CommandEnvelope(CommandId(next_command(W)), ActorId("user"), replica, Timestamp(u64.to_i64(Now)), None(), Execute(), Command)` | commands.md section 3 (`CommandEnvelope` field order, `ExecutionMode::Execute`); transition steps 1 to 4 need an id, an actor, a replica and a timestamp; `Timestamp` exact conversion as in `app.tick_command` |
| 35 | Actor of window commands | `ActorId("user")` | the smallest reading: state-model.md section 8 names `ActorId("user")` as the user actor (`actor.is_user`); the window has one actor (runtime.md section 2.2, "the one actor the window has") |
| 36 | Command counter | `next_command` starts at 1 (`CommandId` is valid from 1); `app.spent` advances it by one per envelope built by an accepted chain; a rejected step leaves it unchanged | commands.md section 3 (`CommandId` valid range 1 ..= u64::MAX); runtime.md rule that a rejection leaves the window state unchanged; the brief (incremented once per envelope) |
| 37 | Which tables take an envelope | only `cmd:project.new` and `cmd:document.create` take a `CommandEnvelope` in the translated tables; `cmd:sprite.create` and `cmd:layer.create` take the replica only, so their routes build no envelope and no counter step | the translated signatures of `tr/nl` (persistence/commands-project-document.nl and the editor structure files, not edited); the brief lists the same two tables |
| 38 | Command value of an envelope | `Project(New(Name))` for `project.new` and `Document(Create(Project, Name, Kind, Description))` for `document.create`, as helpers `app.project_new_command` and `app.document_create_command` with a signature (so the constructor names resolve) | commands.md section 1 (`Command::Project`, `Command::Document`); `ProjectCommand::New { name }` and `DocumentCommand::Create` (commands-project-document.md sections 2 and 3) |
| 39 | Window threading of chains | the create chains return `result(pair(app_window, array(effect)), str)`, so the counter and the window state travel together; the routes outside the window (`ws.pixel_edit.click`, `menu.route`, `cmd:app.tick`) are lifted by `app.lift` and `app.lift_option` | needed to step the counter once per accepted envelope (row 36); the lift changes no command's result |
| 40 | Sprite chain without a document | the replica is checked before the modal closes (`app.sprite_submit`), so an unset replica leaves the form open; the document's id is `document.new_id(app(W), replica)` on the state before `document.create`, the state its allocation reads (persistence/commands-project-document.md row 7) | the earlier block used the state after the create; R3 (the chain order) |
| 41 | `layer.count` | not a new definition: `layer.count(S, D, Sp)` is defined in structure/layers.md (section of the layer queries) and `app.layer_new_in` uses it | brief item 3 (use the existing query) |
| 42 | `document.new_id` | not a new definition: `document.new_id(State, Replica)` is defined in persistence/commands-project-document.md, and `app.doc_then_sprite` now passes the pre-create state and the unwrapped replica | brief item 3 |
| 43 | Acceptance and gate for the replica error | AC-ARCH-072.2 (create routes before the replica is set), TEST-ARCH-171 verifies it (prose method), TEST-ARCH-171 is in the completion gate of WP-03 and WP-03's gate count is 36 (implementation/dependency-graph.md) | specval AC-VER-023.3, AC-VER-023.4, AC-VER-023.5 (the three checks that reject an orphaned code, an unverified AC and a gate mismatch) |

## Event ids of the modal controls (50000 to 50099)

| Id | Form | Control | Effect |
|---|---|---|---|
| 50000 | `NewProject` | Field "Name" | draft (default `Project`) |
| 50001 | `NewProject` | Create (default) | `cmd:project.new`, then `cmd:ui.modal_close` Confirm |
| 50002 | `NewProject` | Cancel | `cmd:ui.modal_close` Cancel |
| 50010 | `sprite.create` | Field "Name" | draft (default `Sprite`) |
| 50011 | `sprite.create` | Number "Width", 1 to `limit.sprite_dim_max` | draft (default 32) |
| 50012 | `sprite.create` | Number "Height", 1 to `limit.sprite_dim_max` | draft (default 32) |
| 50013 | `sprite.create` | toggle RGBA | sets 50020 to 0 |
| 50014 | `sprite.create` | toggle Grayscale | sets 50020 to 1 |
| 50015 | `sprite.create` | toggle Indexed | sets 50020 to 2 |
| 50016 | `sprite.create` | toggle Transparent | sets 50021 to 0 |
| 50017 | `sprite.create` | toggle Background colour | sets 50021 to 1 |
| 50018 | `sprite.create` | OK | the sprite chain (rows 19, 20), then the close |
| 50019 | `sprite.create` | Cancel | `cmd:ui.modal_close` Cancel |
| 50020 | (not a control) | colour mode draft | 0 RGBA, 1 Grayscale, 2 Indexed; RGBA when none |
| 50021 | (not a control) | background draft | 0 Transparent, 1 Background colour; Transparent when none |
| 50090 | any other kind | Cancel | `cmd:ui.modal_close` Cancel |

Other ids used: the layer `+` is 20000 (WG-6736 Q1). The Name field 20200 is drawn by the layer sheet and is not routed (row 14).

## Changed blocks (this change)

- `view-models.md` section 1: `app.view` takes `AppWindow` and appends `view.modals`; new block `view.modals` (scrim, top modal, widths, rows, buttons, the three panel layouts); the function table row `view_modals` is now `view.modals`.
- `view-models.md` section 6: `UiTransient.form`, `FormValue`, `AppWindow`, block `app.window` (`ui_transient.initial`, the `ui_transient` and `app_window` setters, `app.form_put`, `app.form_text`, `app.form_int`).
- `runtime.md` section 1.3: `app.init :: app_window`.
- `runtime.md` section 2.2: prose (window state, routing, layer and form routes) and block (`app.after_window`, `app.window_after`, the toggles, `app.layer_new`, the sprite and project chains, `app.click`, `app.routed`, `app.run`, `app.step`); `app.after` is replaced.
- `menus-tools-window-settings-help.md` section 7: `menu.route` row 1002.
- WG-6781 round 2 (this change): `runtime.md` section 1.3 (`app.init` takes `None()` and `next_command` 1), section 2.2 (the `Started` prose, the window-state prose, `app.envelope`, `app.replica_value`, `app.has_replica`, `app.spent`, `app.lift`, `app.lift_option`, the replica checks and the counter threading in every create chain, `app.step` with `Started`); `view-models.md` section 6 (`AppWindow` with `replica: Option<ReplicaId>` and `next_command`, the setters); `commands.md` section 4.1 (`err:app.replica_missing`); `runtime.md` section 7 (AC-ARCH-072.2); `tests.md` (TEST-ARCH-171); `implementation/work-packages.md` and `dependency-graph.md` (WP-03 gate, 36 tests); `tools/eidovra-spec/std-ui-types.txt` (`Started`).

## Questions for the coordinator

- Question 1 is decided (row 5). Two follow-ups: the Noema standard library's `std.app.Event` must gain `Started(u64)` before `translate commit` will accept `std-ui-types.txt` (the stale check), and the trace must record the entropy, as the owner's decision says. Neither is in this branch's checks.
- The `Err` strings of the app chain (`"app.replica_missing"`, `"validate.project_not_open"`) carry no `err:` prefix, as the existing blocks do. If the logged code must carry the prefix, every `Err` string of `app.*` changes together (row 33).
- AC-ARCH-072.2 is a prose criterion (see above); a formula form would be a block of the test harness.

Earlier questions still open (numbering of the first round):

2. **Background colour of New sprite.** The option "Background colour" passes the session background `PixelValue` unconverted (row 25). `sprite.create` says the boundary converts the session colour to the colour mode. Options: (a) the window converts with a block (`colour.to_mode(Mode, V)`, which the spec does not state), (b) the form drops the option, (c) keep as is and let an unmatched mode refuse with `err:draw.color_mode_mismatch`. Recommendation: (c) now, and (a) when the conversion is stated.
3. **Scrim token.** `design-system/color.md` states no scrim token, though dialogs-notifications-progress.md section 1.3 cites one. Recommendation: add `theme.scrim` (40 % black) to the DS tokens; `view.scrim` is the placeholder until then.
4. **Modals of the other 11 kinds.** They draw a title "Dialog" and a Cancel button only (row 10). Recommendation: each kind gets its own controls in its owner's section, and this generic panel is removed then.
5. **Pixel ratio on the New sprite form.** SCN-04 step 3 names it; the brief's form does not. Recommendation: add a Number pair (x, y) in the next round with the default 1:1; it is not hard to reverse.
6. **Layer `+` placement.** Row 17: `Root { above: active }` fails for a nested active layer. Recommendation: `InGroup { group: parent, above: active }` when the active layer has a parent, which needs `layer.parent_of` (not stated).
7. **Owner defect, `cmd:ui.modal_close` (commands-queries.md).** The generated signature has `(ModalId, State)`: the `Outcome` that row 2 returns (`ok(ui.modal_removed(State, Modal), Outcome, [])`) is not a parameter, so every call with an outcome is a `spec.call-arity` hole. The `Result` of the command is the outcome, but the `Result` field states no backtick type, so no `value` definition exists. Recommendation for the owner: state `Result: ModalOutcome` in backticks, which makes `cmd:ui.modal_close.value.2` the outcome and fixes the arity. Not changed here (owner's section).

## Holes that remain

Reached from the roots after this change (translation of this branch, `reach.py`):

- `$app.init`: 56 reached, 1 hole: `ui:panel.palette_remap` (`spec.view-model-variable-undeclared:Usage`), pre-existing and not from this change.
- `$app.view`: 400 reached, 0 holes.
- `$app.step`: 1324 reached, 6 holding: `ui:panel.palette_remap` (as above); `$history_append` (`spec.unknown-function:store_request.append_history`, persistence, not from this change); and four holes that the create routes now reach because `cmd:project.new` and `cmd:document.create` type-check: `$create` (`spec.unknown-function:store_request.create`), `$document.created_state` and `$project.created_state` (`spec.unknown-function:revision.object_hash`), `$project.scratch_location` (`spec.unknown-function:store_location.scratch`). These are definitions in persistence (`commands-project-document.md` and its store helpers), owned by the persistence agents; they are the holes of the command bodies the window now calls.
- New hole outside the closure of the roots: `AC-ARCH-072.2` (`spec.criterion-is-prose:unit`). Its criterion is prose, the same class as the other 4,773 acceptance criteria of the spec; it is not a formula.
- Before this change `$app.step` also reached `$app.doc_then_sprite` and `$app.new_project_submit` (`spec.ill-typed: ReplicaId vs CommandEnvelope`); both are fixed by rows 34 to 40.
- Holes reached from the window's closure in `layers.md`, `sprite.md` and the chain of `cmd:sprite.create`: none reported for this change.
