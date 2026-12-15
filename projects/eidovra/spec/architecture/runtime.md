# Runtime and event loops

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §4, §5, §8, §14.
Decisions: [ADR-0102](../decisions/ADR-0102.md) (single writer), [ADR-0106](../decisions/ADR-0106.md)
(effect ordering), [ADR-0108](../decisions/ADR-0108.md) (UI read path), [ADR-0113](../decisions/ADR-0113.md)
(blob source and sink), [ADR-0118](../decisions/ADR-0118.md) (reply channel, system actor, inbox bound).

`eidovra-runtime` is the boundary crate that turns the outside world into commands and the core's
effects into outside actions. It owns the one live `AppState`. It contains no domain logic: every
rule is in `transition` or `query`.

## 1. Components

| Component | Kind | Crate | Role |
|---|---|---|---|
| `Runtime` | struct | `eidovra-runtime` | Holds `AppState`, the inbox, the runner, the timer adapter, the blob adapters and the system command counter. Single writer. |
| `apply` | fn | `eidovra-runtime` | The only writer of `AppState` (archlint ARCH-LINT-012). |
| `EffectRunner` | trait | `eidovra-runtime` | Boundary executor of effects (§3). |
| `TimerAdapter` | trait | `eidovra-runtime` | Implements `TimerRequest` with the host clock (§5). |
| `BlobSource`, `BlobSink` | traits | `eidovra-runtime` | Content-addressed bytes for `ByHash` inputs and spilled outputs (ADR-0113). |
| `Inbox` | struct | `eidovra-runtime` | Bounded FIFO of `RuntimeInput` (§1.2). |

### 1.1 Traits

```rust
pub trait EffectRunner {
    /// Executes effects in list order (ADR-0106). Each result is submitted to the inbox as
    /// `RuntimeInput::Submit` with the actor `system`, `ReplyTo::none()` and `issued_at` set by the host.
    fn run(&mut self, effects: Vec<Effect>, inbox: &Inbox);
}

pub trait TimerAdapter {
    /// `WakeAt(t)` replaces the armed wake; `Cancel` clears it. Delivers `app.tick` at or after `t` (§5).
    fn set(&mut self, request: TimerRequest, now: Timestamp);
}

pub trait BlobSource {
    /// Bytes of a content hash, or `None` when the hash is not held.
    fn get(&self, hash: &ContentHash) -> Option<Vec<u8>>;
}

pub trait BlobSink {
    /// Stores bytes under their content hash. The adapter computes the hash itself and rejects a mismatch.
    fn put(&mut self, hash: ContentHash, bytes: &[u8]) -> Result<(), BlobError>;
}

pub enum RuntimeInput {
    Submit(CommandEnvelope, ReplyTo<Outcome>),                      // applied by apply
    Query(QueryEnvelope, ReplyTo<Result<QueryResult, QueryError>>), // answered from the current state, never changes it
}
```

### type:ReplyTo

- **Owner:** ARCH

```rust
pub struct ReplyTo<T> { /* one-shot sender of T; boundary type, never stored in AppState */ }

impl<T> ReplyTo<T> {
    pub fn none() -> ReplyTo<T>;      // system inputs whose sender needs no answer
    pub fn send(self, value: T);      // consumes the sender
}
```

`ReplyTo<T>` is a one-shot sender. If the sender is dropped without a value (the runtime has stopped), the
waiting submitter receives `Outcome::Rejected(err:app.host_stopped)` (ADR-0118). It is created by the host and
is part of `eidovra-runtime`, not of the core (rulings-r1 R1.1 covers only core types that `AppState` names).

### type:Inbox

- **Owner:** ARCH

```rust
pub struct Inbox { /* bounded FIFO of RuntimeInput; crossbeam-channel native, VecDeque in the browser */ }
```

`Inbox` is a boundary FIFO (`crossbeam-channel` native; a `VecDeque` behind the single browser thread). Host
submissions are refused at `INBOX_MAX` (§1.2); system inputs are never refused.

### type:Outcome

- **Owner:** ARCH

```rust
pub enum Outcome {
    Applied { effects: Vec<EffectId>, receipts: Vec<CommandReceipt> },   // Execute; receipts are the DomainEvent::Receipt values, in order (commands.md §4.2)
    Previewed {
        effects: Vec<Effect>,                  // the same effect values Execute would run (ADR-0111, transition.md §5); never run
        descriptions: Vec<EffectDescription>,  // describe_effects(&effects), for display only
        state_epoch: u64,
    },                                         // DryRun
    Rejected(CommandError),                    // the envelope failed; state unchanged (R2)
}
```

`Previewed` carries the effect values of the dry run. Descriptions are derived only by the pure
`describe_effects` (effects-jobs.md §1.2); the preview never shows a state as a replacement for effects.
The `Outcome` type is the only result a submitter receives for `Submit`, so MCP, CLI and SDK callers
receive `CommandError`, the dry-run preview and the effect ids through it (DEF-ARCH-R1-107).

### 1.2 Inbox capacity

`INBOX_MAX = 1024` host submissions (CLI, MCP, UI) may be pending. A host `Submit` or `Query` that finds
the inbox full receives `Outcome::Rejected(err:app.inbox_full)` (details `limit = 1024`) at once. System
inputs (effect results and ticks) are never dropped: their producer waits until there is space. If the
runtime has stopped, a dropped `ReplyTo` makes the waiting submitter see `Outcome::Rejected(err:app.host_stopped)`
(ADR-0118).

### 1.3 Start-up input

### type:RuntimeStartup

- **Owner:** ARCH

```rust
pub struct RuntimeStartup {
    pub capabilities: CapabilityReport,        // PLAT (platforms/types.md §6)
    pub gpu_limits: Option<GpuLimits>,         // REN (rendering/gpu-architecture.md §9); None exactly when capabilities.gpu_backend is None
    pub derived_policy: EvictionPolicy,        // incremental-computation.md §4; set by the composition root for the profile (ADR-0117)
}

impl Runtime { pub fn start(startup: RuntimeStartup, /* adapters */) -> Runtime; }
impl AppState { pub fn initial(startup: &RuntimeStartup) -> AppState; }   // pure: the empty state of state-model.md §7 with `session.startup` and `derived.policy` set
```

The composition root reads the platform once at start-up and passes the report and the adapter limits together in this one value (ADR-0094; `platforms/browser-host.md` §3.2; ADR-0920 item 10). The core never queries the adapter, and no function of the core reads `session.startup` to decide a generated, rendered or exported value: the Diagnostics panel of UI displays the capability report from it (`platforms/_interfaces.md`), and REN's adapter reads its own copy of the limits. `PlatformHost` is not a type of this specification.

**The first state.** `AppState::initial(&startup)` is the empty state of `state-model.md` section 7 with `session.startup` and `derived.policy` set from `startup`. Each layer is the value its owner states: `project_state.empty` (`data-model/project-document.md` section 1), `session_state.initial` (`state-model.md` section 7), `ui_state.initial` (`frontend/application-shell/types.md` section 1) and `derived_store.initial` (`state-model.md` section 3). `app.init` is the application's first state for the desktop host: `app_state.initial` applied to `runtime_startup.desktop`, the start-up value of the native Windows profile, which is the capability report `capability_report.native_windows` (`platforms/capability-matrix.md` section 3.2), the adapter limits `gpu_limits.desktop` (`rendering/gpu-architecture.md` section 9) and the native eviction policy `eviction_policy.native` (`architecture/incremental-computation.md` section 4.2). A pure function cannot read the platform, so the one start-up value `app.init` uses is stated here; the composition root passes the value it read in its place and calls `app_state.initial` with it (ledger WG-6730, row 1).

```noema app.init
def runtime_startup.desktop :: runtime_startup.
runtime_startup.desktop := RuntimeStartup(capability_report.native_windows, Some(gpu_limits.desktop), eviction_policy.native).

def app_state.initial :: runtime_startup -> app_state.
app_state.initial(Startup) :=
    AppState(project_state.empty, session_state.initial(Startup), ui_state.initial, derived_store.initial(derived_policy(Startup))).

def app.init :: app_window.
app.init := AppWindow(app_state.initial(runtime_startup.desktop), ui_transient.initial, None(), 1).
```


## 2. apply and ordering

```rust
impl Runtime {
    pub fn apply(&mut self, input: RuntimeInput) {
        match input {
            RuntimeInput::Submit(env, reply) => {
                let mode = env.mode;
                match transition(&self.state, &env) {
                    Ok((next, effects)) => match mode {
                        ExecutionMode::Execute => {
                            let ids = effect_ids(&env.actor, env.id, &effects);
                            let receipts = receipts_of(&effects);      // DomainEvent::Receipt values, in order
                            if let Err(e) = self.append_audit(&env, &next) {   // R3a: audit record appended first (rulings-r1 R2.4)
                                reply.send(Outcome::Rejected(e));
                                return;
                            }
                            self.state = next;                 // R3: state stored before effects run
                            reply.send(Outcome::Applied { effects: ids, receipts });
                            self.runner.run(effects, &self.inbox);   // only in Execute
                        }
                        ExecutionMode::DryRun => {
                            let state_epoch = next.session.epoch;
                            let descriptions = describe_effects(&effects);
                            self.last_preview = Some((next, effects.clone()));  // host may show it; never stored as state
                            reply.send(Outcome::Previewed { effects, descriptions, state_epoch });
                        }
                    },
                    Err(e) => {
                        if e.code == "err:permission.denied" {
                            // R3b: the AuthorizationDenied record (path command, transaction child or effect egress)
                            // is appended here, before the reply; the state is not touched
                            self.append_denial_audit(&env, &e);
                        }
                        self.report_rejection(&env, &e);       // boundary log, not state
                        reply.send(Outcome::Rejected(e));
                    }
                }
            }
            RuntimeInput::Query(q, reply) => reply.send(query(&self.state, &q)),
        }
    }
}
```

`append_denial_audit` builds the `AuthorizationDenied` record with SEC's pure `denial_record(&self.state, &env)`
(it names the command, the capability text and the path, `security/audit-and-secrets.md` §2.1; raised to SEC as
DEF-SEC-R9-316) and appends it through the same audit path as `append_audit`. The runtime calls it on the `Err` branch for
every `err:permission.denied` of `transition`, which includes the refusal of `authorize_effects` (path `effect egress`).
A failed append of a denial record is written to the boundary log and does not change the reply, because the state is
already unchanged on `Err`.

`append_audit` writes the security audit record of an agent-issued command through `Effect::Store`
(SEC, PER). If the append fails, the state is not stored and the submitter receives `Outcome::Rejected` with the
store's error code. `QueryEnvelope` is the query form of the envelope (queries.md §1).

Rules:

| Rule | Statement |
|---|---|
| R1 | Inputs are applied one at a time in the order they entered the inbox. |
| R2 | A rejected envelope leaves `self.state` untouched, is returned to the submitter through its reply, and is written to the boundary log. It never enters `diag` (state is unchanged on `Err`, contracts §4). |
| R3b | A refusal by `authorize_effects` (transition.md §2 step 5c) is a refusal like any other: `transition` returns `Err`, `apply` stores nothing and runs nothing, and the `AuthorizationDenied` record of path `effect egress` is appended by `append_denial_audit` on the `Err` branch of `apply` (§2), through the audit path of R3a, before the reply is sent. |
| R3a | New session state is committed only after the security audit record of the command is appended (rulings-r1 R2.4, CI-SEC-21). The audit record is written before `self.state` is replaced. |
| R3 | Effects are run only after the new state is stored, so an effect result always refers to a state that exists. |
| R8 | Before it calls `transition` for a command that reads revision history (`Merge`, `Revert`), `apply` makes the loaded entries complete: it runs PER's pure ancestry walk over the loaded `RevisionIndex` (ADR-0863) and loads the missing entries with the store rounds of ADR-0863 item 2. The entries are immutable values fixed by their `RevisionRef`, so this changes no application meaning. `transition` then reads them through one path, transition.md §2.6. |
| R4 | `DryRun` never calls the runner. Its result is kept as a preview only. |
| R5 | `query` requests are answered from the state current at the moment of their turn in the inbox. |
| R6 | `apply` does not block on the runner beyond the time `run` takes to hand off every effect. Synchronous effects run to completion inside `run`; jobs are handed to the pool and report back through the inbox. |
| R7 | A `system` result whose id is in `cancelled_effects` is accepted by the core as a no-op (L8). A result that returns `err:effect.unknown_effect` (L9) is discarded by the runtime, which writes it to the boundary log only. |

The rejection reaches the MCP caller as its `Outcome::Rejected`; the human log receives it through
`report_rejection`, which writes to the platform log sink (`tracing` in the boundary) and not to `AppState`.

### 2.1 Large transactions in the native app (off-frame turn)

A `Submit` of `cmd:txn.apply` whose flat list has more than `UI_INLINE_TXN_COMMANDS_MAX` (100, `performance/budgets.md`)
sub-commands is a **large turn**. The native app never applies it inside an eframe `update` call (AC-PERF-014.5 (c), ADR-1081).
The rule is a property of the drain of §6.1 steps 1 and 4, not a second writer:

| Rule | Statement |
|---|---|
| O1 | The envelope enters the inbox like any input and keeps its place (R1). The drain of §6.1 applies the inputs before it, and stops when the next input is a large turn. |
| O2 | The host then moves the `Runtime` value (it is `Send`) to the turn thread, publishes `Arc<AppState>` of the state at that moment as the frame snapshot (an O(1) clone: `imbl` structures share, ADR-0009), and the thread calls `apply` once for the envelope. Exactly one thread holds the `Runtime`, so rule R1 and the single writer of REQ-ARCH-070 hold. |
| O3 | While the turn runs, the frame loop draws the published snapshot and submits user commands to the inbox. The drain applies none of them until the `Runtime` returns, so every input after the large turn applies after it, in arrival order. A `Query` waits for its turn in the same way (R5). The inbox bound of §1.2 applies. |
| O4 | When `apply` returns, the `Runtime` comes back to the host, the next drain resumes, and the published snapshot is replaced by the new state before the next frame is built. The reply of the envelope is sent by `apply` as for any envelope (the MCP call waits for it). |
| O5 | The headless host (§6.3) and the browser (§6.2) have no frame loop between inputs, apply the envelope in the ordinary turn, and add no turn thread. The count and the routing decision of the MCP host are `mcp/hosting.md` §1.1. |
| O6 | The turn is not a `JobKind`: the transaction is one atomic `transition` and an interrupted turn is not resumable, so no job record or progress exists for it. |
| O7 | This turn is the only mechanism for a large envelope in the native app. The phrase "headless runtime path" in `mcp/hosting.md` §1.1 and "the headless host or a job" in `mcp/generic-tools.md` §2 name this off-frame turn of the one native `Runtime` (the runtime driven without the viewport); there is no second runtime and no job (O6). MCP cites this section and words the native row and the sentence accordingly (DEF-MCP-R10-315). |

The requirement and the test are REQ-ARCH-170 and TEST-ARCH-170 in [gates-requirements.md](gates-requirements.md).

## 2.2 The input step of the application (WG-6739)

`std.app` hosts an application through three definitions (`app.init` of section 1.3, `app.view` of `frontend/application-shell/view-models.md`, and `app.step`): `app.step :: app_window -> u64 -> app.event -> pair(app_window, array(app.command))` takes the window state, the host time `Now` in milliseconds and one `std.app.Event`, and returns the next window state and the `std.app.Command` values the host performs, in order. It is `apply` of section 2 for one input, stated for the one actor the window has, as a pure function of its arguments: the host drains its inbox one input at a time in arrival order (R1), calls `app.step` for each, replaces its window state by the first component before it performs the second (R3), and performs the commands in list order.

**The window state (WG-6781 R2).** `AppWindow` (`view-models.md` section 6) holds `app`, the `AppState` every command and every other function reads, `transient`, the `UiTransient` of the window (its `form` holds the draft of each field of the open modal, by event id), `replica`, the writer namespace of the id allocator, and `next_command`, the counter of the `CommandId` values of the window's envelopes. The roots take `AppWindow`: `app.init` is `AppWindow(app_state.initial(...), ui_transient.initial, None(), 1)`, with no replica, because a pure `app.init` cannot draw the replica from OS entropy (ADR-0201; ledger WG-6781, question 1). The host delivers `Started(Entropy)` exactly once, before any other event and before the first frame, with the entropy it draws; `app.step` on it sets `replica` to `Some(ReplicaId(1 + Entropy rem (2^63 - 1)))`, a value in `1 ..= 2^63-1` (ADR-0201). `app.replica_value` of a window with no replica is `ReplicaId(0)`, a value no replica ever has (WG-6877); no create route reads it, because each ends with `err:app.replica_missing` first. Every create route (`cmd:project.new`, `cmd:document.create`, `cmd:sprite.create`, `cmd:layer.create`) does not run while `replica` is `None`: it ends with `err:app.replica_missing` (`commands.md` section 4.1), which `app.after_window` writes to the boundary log. `app.view` reads the modal drafts. Form drafts never enter `AppState`. The window state is also the boundary state of an `EidEditor` (`platforms/embedding.md`), which the host drives through `eid_step` and `eid_input_event`.

- **Routing.** `app.routed(Win, Now, Event)` is the command the event submits, as the value of that command's table function (`traceability/mechanical-forms.md` section 3.3), or `None` when the event submits no command. `Click(Id, Info)` is routed by `app.click` below; `Info` is the click's `std.app.ClickInfo` (Noema `docs/design/app-runtime.md` section 13a, C15: button, count, modifiers, source). A primary-button click is routed with its `Mods`: `mods.primary` (Ctrl on Windows and Linux, Command on macOS) and `mods.shift` give the Ctrl-click and Shift-click of the layer rows (WG-6947); its count is not read, so the second click of a double click selects again, and the rename a double click starts on a layer row (`panels/layer-hierarchy.md` row L2) is a gap of WG-6880. A secondary-button click routes to the context menu of the control it is on; no control has its context menu wired yet (gap WG-6880), so it submits no command and changes nothing, and a middle, back or forward click submits none. A click by the keyboard (Enter or Space on a focused control, source `Keyboard`) is routed as the primary click it stands for. `MenuPick(Id)` is the pick of the entry `Id` of a menu (`1000 * (m + 1) + n`, `menu.route` in `application-shell/menus-tools-window-settings-help.md` section 7), and `Tick` is `cmd:app.tick` with the host time as a system input (section 5: the adapter submits it when the wake it armed is due). The host time `Now` is a `u64` (`std.app`) and `Timestamp` holds an `i64` (`data-model/identity.md` section on `Timestamp`): `u64.to_i64(Now)` is the same integer, exact for every `Now` of at most `i64::MAX`, and the milliseconds of a real clock lie in `Timestamp::MIN_MS..=Timestamp::MAX_MS`, far below that (a `Now` above `i64::MAX` is outside the specification of the block and fails by name). `TextChanged(Id, S)` and `NumberChanged(Id, N)` set the draft of the field `Id` in `UiTransient.form` and submit no command (WG-6781 R2). This holds for every field: the host draws a `Field` or `Number` with the value the frame gives it, so the uncommitted draft of `panels/common.md` section 4.3 is kept in `UiTransient.form` and `app.view` shows it in place of the stored value (`view.with_drafts`, `view-models.md`). Outside the modal controls, a commit drops the field's draft before it is routed (ledger WG-6784). A click on the toggles of the sprite form (50013 to 50017) sets its draft and submits no command. `Started(Entropy)` submits no command and sets the replica (above). `CanvasPointer(Id, X, Y, Down)` with `Id` 60000 (the canvas of the active sprite, `viewport/state.md` section 10) is the canvas gesture `app.canvas_pointer` below (WG-6781 F): with no modal open, a press starts a gesture when the active tool is one of the drawing tools of `app.canvas_drawn`, a held pointer on another pixel appends a `Move` point, and the release appends an `Up` point and submits `cmd:draw.stroke` (for Line, Rectangle, Filled rectangle, Ellipse and Filled ellipse with only the press and the release point, the two vertices `stroke.vertices_bad` requires, `app.canvas_vertices`; WG-6817), or `cmd:draw.fill` for the paint bucket, through `app.after_window`. The paint bucket fills once, on the press, and holds the gesture until the release like the other tools, so the pointer events of the held button submit nothing and the release submits nothing (WG-6867: with the press routed again on every held-button event, a held click filled once per frame, each fill a command, a history entry and a recomposition). Any other canvas id, and a pointer with no gesture running and no press, submits no command. `StoreDone` submits no command in this version (ledger WG-6739, row 7): a store answer is not yet routed. `FieldCommitted(Id, S)` and `NumberCommitted(Id, N)` are the commit of a field on Enter, focus loss or Tab (`panels/common.md` section 4.3, ADR-0962; Noema `std.app`, WG-6831): on a modal control (50000 to 50099) the commit sets its draft like `TextChanged` and `NumberChanged`; with no modal open, `FieldCommitted` is routed to `ws.pixel_edit.field_commit` (the palette's hex field 20101, `frontend/workspaces/pixel-edit.md` section 3); any other commit, and every `NumberCommitted` outside the modal controls, submits no command in this version (ledger WG-6784).
- **Wheel and keys (WG-6866).** `Wheel(X, Y, Pw, Ph, Dx, Dy, Unit, Mods)` and `Key(K, Pressed, Repeat, Mods)` (`docs/design/app-wheel-key-events.md` of Noema) are applied by `app.wheel` and `app.key` and submit no command to the boundary: the viewport is state of the window (`viewport/state.md` section 3.8). A wheel event is a canvas event only when the pointer is in the Document body of the window of `Pw` by `Ph` points over an active sprite and no modal is open; elsewhere it does nothing. In the canvas, Ctrl (or the logo key) with the wheel zooms about the pointer one step of `DISPLAY_ZOOM_STEPS` per notch, an Up notch (`Dy` positive) zooming in (`wheel-actions.md` section 3 row 5, G-05); the wheel alone zooms about the pointer for a `Line` delta (G-03) and pans for a `Point` delta (G-07); Shift, or a horizontal delta, pans horizontally by `WHEEL_LINE_PT` per notch (G-06); Alt and Ctrl+Shift do nothing yet (colour and frame actions of `wheel-actions.md` are not wired); a Perspective view does nothing yet (the dolly G-28 is not wired). `Unit` is `0` points, `1` lines, `2` pages and `Dx`, `Dy` are thousandths of the unit; a `Line` or `Page` delta is `max(1, round(|D| / 1000))` notches, a `Point` delta is `trunc(|D| / 40000)` notches, one per `WHEEL_LINE_PT` points, with no accumulator across events (ledger WG-6866). A key press (not a release, no modal) forms the canonical chord text of `shortcuts/index.md` section 1 (`app.chord_text`: `Mod` is Ctrl or the logo key) and applies the rows of the default table (section 5) that the window can perform: the tool keys `B`, `E`, `L`, `G`, `U` (second press: Filled Rectangle) and `Shift+U` (second press: Filled Ellipse) submit `cmd:tool.select`, a held key does not repeat a tool select; `Mod+Equal` and `Mod+Minus` zoom one step about the view centre, `1` to `6` and `Mod+1` set the zoom levels; `Shift+N` is New layer (`app.layer_new`) and `Alt+N` New frame (`app.frame_new`, `cmd:frame.create` of one frame after the current one, which then becomes the current frame, as classic editing's New frame does; ADR-1648), neither repeating while held. A chord with no row, or a row the window cannot perform yet, does nothing. `CanvasPointer` carries the modifier bits in its last field; the routing of a press does not read them yet.
- **Modal and layer routing (WG-6781 R3).** While a modal is open, a click is routed to that modal only (`app.modal_click`), and the workspace controls are inert (dialogs-notifications-progress.md section 1.1). With no modal open, a click on `42011` (New layer of the timeline toolbar, `panels/animation-timeline.md` section 7, ADR-1648) or the key `Shift+N` submits `cmd:layer.create` of the active sprite, placed `Root` above the active layer (`view.active_layer`), named `Layer N` with N the number of layers plus one, a visible, unlocked image layer with opacity 255 and blend `Normal` (`structure/layers.md`, `cmd:layer.create`; the name default and the placement are ledger WG-6781 rows 3 and 4); `layer.create` is refused with no active sprite, so the button submits nothing then. The Layer sheet's Name field (20200) is not routed: its text commits on Enter, on focus loss and on Tab (`panels/common.md` section 4.3), and `std.app` has no such event (ledger WG-6781, row 9).
- **New project and New sprite forms.** The File menu row 1001 opens `NewProject` and row 1002 opens `ParameterForm { command: cmd:sprite.create }` (`menu.route`). The form of `NewProject` submits, on its button 50001 (Create), `cmd:project.new` with the draft of 50000 (`Project` when no draft exists), and then `cmd:ui.modal_close` of the form with `Confirm`; the button 50002 (Cancel) closes it with `Cancel`. The form of `sprite.create` submits, on its button 50018 (OK), in this order: `cmd:ui.modal_close` of the form with `Confirm`; then, when there is an active document, one `cmd:sprite.create` in that document; otherwise `cmd:document.create` of a document named by the name draft (kind `Sprite`, empty description) in the active project (`app.sprite_project`: `ws.pixel_edit.active_project`, the project of the active document, else the first open project in id order, the first of `set.elements` of `open_projects`, whose order for ids is id order; with none, `err:validate.project_not_open`; WG-6811), then `cmd:document.activate` of that document, then `cmd:sprite.create` in it. After `cmd:sprite.create`, the new sprite, its layer and its first frame become the document's `ActiveSelection` (`active.put` with the ids of `sprite.created_receipt`, computed on the state before the command): the form is the interactive user's action, and without this write the entry that `cmd:document.activate` recorded for the still empty document stays `None` and no panel shows the sprite (WG-6811, ledger WG-6781-m). The name draft (50010, `Sprite` when no draft exists), the width and height drafts (50011 and 50012, `app.new_sprite_default_size` when none: 64, ADR-1644), the colour mode (50020: 0 RGBA, 1 Grayscale, 2 Indexed with transparent index 0; RGBA when none) and the background (50021: 0 Transparent, 1 the session background colour, `colour.background`; Transparent when none) form the payload. Each command is applied to the state the previous one returned; the first `Err` stops the chain, leaves the window state as it was before the step and writes `LogWrite` of its code (`app.after_window`). The button 50019 (Cancel) closes the form with `Cancel`. A modal of another kind has the one button 50090 (Cancel) in this version (ledger WG-6781, row 19).
- **The canvas composites (WG-6837).** `app.step` is `app.input_step`, the routing above, followed by `composite.refresh` of the window's `AppState` (`incremental-computation.md` section 5.1, ADR-1089). An accepted command has refreshed the composites already (`transition.finish`, step 5d); the refresh at the end of the step also covers a state written outside `transition.finish`, such as the `active.put` of the New sprite form, so the composite `app.view` reads is that of the state it is given. A refresh with nothing marked and nothing newly shown leaves every composite as it is.
- **A rejection** (`Err`) leaves the state untouched (R2) and is written to the boundary log, `report_rejection`: the host command `LogWrite` with the error code. Nothing else is performed.
- **An accepted command** goes through steps 6 and 7 of `transition` (`architecture/transition.md` section 2.3, `transition.finish`): the epoch of the session and of the derived store advances by one and the wake of the state is armed, and the effects of the finalisation follow the effects of the command. The host commands are, in this order: `WindowSetTitle(view.title(State2))` when the title changed, the commands of the effects in list order (`app.effect_commands`: the effects whose executor section 3 names as the boundary and for which `std.app.Command` has an operation), and `WindowClose` when `quit_requested` became true (section 4: the host exits after the batch).
- **The routed tick's command id** (ledger WG-6756 W27, WG-6746 R6b): `app.tick_requester` is the next id of the actor `system`, and an accepted tick records it in `last_command_per_actor` (`app.recorded`), because the window path restates `transition` steps 6 and 7 through `transition.finish`, which advances the epochs only (state-model S8: `system` is recorded like any other actor).
- **Not restated here** (ledger WG-6739, rows 8 to 12): steps 1 to 4 of `transition` (authorization, envelope validation, precondition, project gate: the window has no envelope, no `CommandId` and no `ActorId` in `std.app`), step 5b (`edit.reconcile`), step 5c (`authorize_effects`), step 8 (the `Emit(CommandApplied)` effect, which no host command carries) and step 9 (`insert_job_records`), and the effects that `std.app.Command` has no operation for (`Store`, `Job`, `CancelJob`, `Gpu`, `WriteFiles`, `PickFile`, `OpenExternal`, `Notify`, `Emit`, clipboard reads and image and html writes).

**Start-up (WG-6851, ADR-1550).** The first frame is the skeleton of `app.init` and reads nothing from disk. The `Started` step then makes the window useful, in memory: it sets the replica (above) and opens a blank document. `app.started(W, Now)` is the chain of the New project and New sprite forms with their defaults and no form: `cmd:project.new` of a project named `Project`, `cmd:document.create` of a sprite document named `Sprite` in it, `cmd:document.activate` of that document and `cmd:sprite.create` of a `app.new_sprite_default_size` x `app.new_sprite_default_size` (64 x 64, ADR-1644) RGBA sprite with a transparent background, the same chain as `app.sprite_new_doc` (section 2.2, WG-6811), so the sprite, its first layer and its first frame become the active selection of the document; the activation also binds the viewport to the document and sets its zoom to Fit (`app.bound`, next paragraph). The step is one accepted window step, so it advances the epochs and arms the wake like any other. It issues no command that touches a disk (`app.command_touches_disk`: `StorageWrite`, `StoreAppend`, `PickFile`, `WriteFile`), only `WindowSetTitle` and, if the chain is refused, the `LogWrite` of its code.

**The first view of a document is Fit (WG-6975, ADR-1644).** The shell rebinds the viewport whenever a document is activated (`viewport/state.md` section 1.4), and `app.doc_activate` is where the window does it: after `cmd:document.activate` and the creation of the sprite, `app.bound(W, D)` runs for the activated document `D`. The first time a document is bound in a session (start-up blank document, New, Open), the viewport's zoom becomes Fit (`ViewportState.zoom_fit`, `viewport/state.md` section 3.9): the host draws the sprite at the largest scale of the fit rule (`viewport/state.md` section 3.5) for the rectangle of the viewport, and keeps it so across resizes. A document that was bound before keeps whatever zoom it had, Fit or a scale, and its pan: its re-activation changes neither. The fact "this document has been bound in this session" is the field `UiTransient.viewed`, the set of the ids of the documents the viewport has been bound to in this session; it is session-only window state, never in `AppState`, never persisted, never undoable (`view-models.md` section 6). The application holds no window size and no event carries one: the view takes no size and the host computes the Fit scale from the laid-out rectangle of the canvas node (`std.ui.SurfaceView.zoom` is `ZoomFit`, Noema `docs/design/app-runtime.md` sections 4.3 and 6.3), so a first view before the first frame needs no special case and no deferral. Every surface event carries the scale in use (`scale`, section 6.4 of that document); a zoom action from Fit starts from that scale and stores a plain scale, which ends Fit. `cmd:viewport.fit` and View > Fit to window set Fit again.

**Restore is not wired (ADR-1550).** The rule of the ADR is that a session saved by an earlier run is restored in preference to the blank document. This needs three things that do not exist yet: a record of the last session (the open projects, their documents and the active document, written when they change), a host operation that reads it and returns it as an event (`std.app.Command` has `StorageWrite` and `StoreAppend` but no read, and `std.app.Event` has no loaded-session event), and saved projects to open (the application does not save or load a project yet). Until they exist the blank document is the whole of the start-up, and `app.started` is the whole of the rule. When they exist, the request is made by the `Started` step and the answer arrives as an event after the first frame (the store effects are asynchronous, WG-6834): a restored session replaces the blank document while that document has no edit, and opens beside it otherwise.

```noema app.step
def app.one :: app.command -> array(app.command).
app.one(C) := array.tabulate(1, I, C).

def app.cat :: array(app.command) -> array(app.command) -> array(app.command).
app.cat(A, B) :=
    array.tabulate(array.len(A) + array.len(B), I, ( I < array.len(A) -> array.at(A, I) ; array.at(B, I - array.len(A)) )).

def app.effect_commands :: effect -> array(app.command).
app.effect_commands(E) :=
    case(E, [ Timer(R) => case(R, [ WakeAt(T) => app.one(TimerWakeAt(ui.ts(T))), Cancel() => app.one(TimerCancel()) ])
            , Clipboard(R) => case(R, [ WriteText(S) => app.one(ClipboardWrite(S)), _ => array.empty() ])
            , Log(L) => app.one(LogWrite(message(L)))
            , _ => array.empty() ]).

def app.commands_of :: array(effect) -> int -> array(app.command).
app.commands_of(Es, I) :=
    array.fold(app.add_effect_commands, array.empty(), array.tabulate(max(0, array.len(Es) - I), K, array.at(Es, I + K))).

def app.add_effect_commands :: array(app.command) -> effect -> array(app.command).
app.add_effect_commands(Acc, E) := app.cat(Acc, app.effect_commands(E)).

def app.title_commands :: app_state -> app_state -> array(app.command).
app.title_commands(Before, After) :=
    ( view.title(Before) == view.title(After) -> array.empty() ; app.one(WindowSetTitle(view.title(After))) ).

def app.quit_commands :: app_state -> app_state -> array(app.command).
app.quit_commands(Before, After) :=
    ( quit_requested(session(After)) and (\+ quit_requested(session(Before))) -> app.one(WindowClose()) ; array.empty() ).

def app.accepted :: app_state -> app_state -> array(effect) -> pair(app_state, array(app.command)).
app.accepted(Before, Next, Effects) :=
    Done is transition.finish(Next, Effects),
    ( fst(Done),
      app.cat(app.cat(app.title_commands(Before, fst(Done)), app.commands_of(snd(Done), 0)), app.quit_commands(Before, fst(Done))) ).

def app.envelope :: app_window -> u64 -> command -> command_envelope.
app.envelope(W, Now, C) :=
    CommandEnvelope(CommandId(next_command(W)), ActorId("user"), app.replica_value(W), Timestamp(u64.to_i64(Now)), None(), Execute(), C).

def app.replica_value :: app_window -> replica_id.
app.replica_value(W) :=
    case(replica(W), [ Some(R) => R, None() => ReplicaId(0) ]).

def app.has_replica :: app_window -> bool.
app.has_replica(W) :=
    case(replica(W), [ Some(_) => true, None() => false ]).

def app.spent :: app_window -> app_window.
app.spent(W) := app_window.with_next_command(W, next_command(W) + 1).

def app.lift :: app_window -> result(pair(app_state, array(effect)), str) -> result(pair(app_window, array(effect)), str).
app.lift(W, R) :=
    case(R, [ Err(C) => Err(C)
            , Ok(P) => Ok((app_window.with_app(W, fst(P)), snd(P))) ]).

def app.lift_option :: app_window -> option(result(pair(app_state, array(effect)), str)) -> option(result(pair(app_window, array(effect)), str)).
app.lift_option(W, O) :=
    case(O, [ None() => None(), Some(R) => Some(app.lift(W, R)) ]).

def app.project_new_command :: project_name -> command.
app.project_new_command(N) := Project(New(N)).

def app.document_create_command :: id(project) -> document_name -> document_kind -> str -> command.
app.document_create_command(P, N, K, D) := Document(Create(P, N, K, D)).

def app.sprite_doc_name :: app_window -> document_name.
app.sprite_doc_name(W) := DocumentName(app.form_text(W, 50010, "Sprite")).

def app.after_window :: app_window -> result(pair(app_window, array(effect)), str) -> pair(app_window, array(app.command)).
app.after_window(W, R) :=
    case(R, [ Err(Code) => ( W, app.one(LogWrite(Code)) )
            , Ok(P) => app.window_after(W, fst(P), app.accepted(app(W), app(fst(P)), snd(P))) ]).

def app.window_after :: app_window -> app_window -> pair(app_state, array(app.command)) -> pair(app_window, array(app.command)).
app.window_after(W, W2, Done) :=
    ( view.top_modal_id(fst(Done)) == view.top_modal_id(app(W))
      -> ( app_window.with_app(W2, fst(Done)), snd(Done) )
      ; ( app_window.with_transient(app_window.with_app(W2, fst(Done)), ui_transient.with_form(transient(W), map.empty())), snd(Done) ) ).

def app.is_sprite_form :: app_state -> bool.
app.is_sprite_form(State) :=
    case(view.top_modal(State), [ None() => false
                                , Some(M) => case(kind(M), [ ParameterForm(C) => C == CommandRef("sprite.create"), _ => false ]) ]).

def app.zoom_ctl :: u32 -> bool.
app.zoom_ctl(Id) := Id >= 61000 and Id =< 61004.

def app.zoom_preset :: int -> int.
app.zoom_preset(I) := array.at([ 1, 2, 3, 4, 5, 7, 11, 19, 35 ], I).

def app.zoom_set :: app_window -> f64 -> app_window.
app.zoom_set(W, Z) := ( app.modal_open(app(W)) or (\+ app.has_sprite(app(W))) -> W ; app_window.with_app(W, viewport.zoomed_to(app(W), Z)) ).

def app.zoom_click :: app_window -> u32 -> app_window.
app.zoom_click(W, Id) :=
    Z is view.zoom_f(app(W)),
    ( Id == 61000 -> ( app.modal_open(app(W)) or (\+ app.has_sprite(app(W))) -> W ; app_window.with_app(W, viewport.placed(app(W), 0.0, 0.0, Z)) )
    ; ( Id == 61002 -> app.zoom_set(W, viewport.step_out(Z, 1))
      ; ( Id == 61004 -> app.zoom_set(W, viewport.step_in(Z, 1)) ; W ) ) ).

def app.zoom_choice :: app_window -> u32 -> app_window.
app.zoom_choice(W, I) := app.zoom_set(W, viewport.ladder_at(app.zoom_preset(min(I, 8)))).

def app.zoom_slide :: app_window -> i64 -> app_window.
app.zoom_slide(W, N) := app.zoom_set(W, viewport.ladder_at(N)).

def app.choice_step :: app_window -> u64 -> u32 -> u32 -> pair(app_window, array(app.command)).
app.choice_step(W, Now, Id, I) :=
    ( Id == 61001 -> ( app.zoom_choice(W, I), array.empty() )
    ; ( app.modal_open(app(W)) -> ( W, array.empty() )
      ; ( Id >= 42100 and Id =< 42116 -> app.run(W, app.toolbar_press(W, view.timeline_more_code(Id, I)))
        ; app.run(W, app.lift_option(W, ws.pixel_edit.choice(app(W), Id, I))) ) ) ).

def app.toggle_step :: app_window -> u32 -> bool -> pair(app_window, array(app.command)).
app.toggle_step(W, Id, On) :=
    ( app.modal_open(app(W)) -> ( W, array.empty() ) ; app.run(W, app.lift_option(W, ws.pixel_edit.toggled(app(W), Id, On))) ).

def app.is_toggle :: app_window -> u32 -> bool.
app.is_toggle(W, Id) := app.is_sprite_form(app(W)) and Id >= 50013 and Id =< 50017.

def app.toggled :: app_window -> u32 -> app_window.
app.toggled(W, Id) :=
    app.form_put(W, ( Id =< 50015 -> 50020 ; 50021 ),
                 Number(( Id == 50013 -> 0 ; Id == 50014 -> 1 ; Id == 50015 -> 2 ; Id == 50016 -> 0 ; 1 ))).

def app.layer_absent :: sprite -> id(layer) -> bool.
app.layer_absent(Old, L) := ( map.has(layers(Old), L) -> false ; true ).

def app.layer_made :: id(document) -> array(id(layer)) -> pair(app_state, array(effect)) -> result(pair(app_state, array(effect)), str).
app.layer_made(D, New, P) := ( array.len(New) > 0 -> Ok((active.written_target(fst(P), D, Layer(array.at(New, 0))), snd(P))) ; Ok(P) ).

def app.layer_shown :: id(document) -> sprite -> result(pair(app_state, array(effect)), str) -> result(pair(app_state, array(effect)), str).
app.layer_shown(D, Old, R) :=
    case(R, [ Err(C) => Err(C)
            , Ok(P) => app.layer_made(D, array.filter(app.layer_absent(Old), map.keys(layers(sprite_of(fst(P), D, id(Old))))), P) ]).

def app.layer_new_in :: app_window -> id(document) -> sprite -> result(pair(app_window, array(effect)), str).
app.layer_new_in(W, D, Sp) :=
    S is id(Sp),
    app.lift(W, ( app.has_replica(W) ->
                  app.layer_shown(D, Sp, cmd:layer.create(D, S, Image(),
                                   LayerName(str.concat("Layer ", int.to_text(layer.total(app(W), D, S) + 1))),
                                   Root(view.active_layer(app(W))),
                                   LayerFlags(true, false, false, false, false, false, false, false, false),
                                   255, Normal(), app.replica_value(W), app(W)))
                ; Err("app.replica_missing") )).

def app.layer_new :: app_window -> option(result(pair(app_window, array(effect)), str)).
app.layer_new(W) :=
    case(view.open_document(app(W)),
         [ None() => None()
         , Some(Doc) => case(view.active_sprite(app(W)),
                             [ None() => None(), Some(Sp) => Some(app.layer_new_in(W, id(Doc), Sp)) ]) ]).

def app.frame_shown :: id(document) -> id(sprite) -> int -> result(pair(app_state, array(effect)), str) -> result(pair(app_state, array(effect)), str).
app.frame_shown(D, Sp, At, R) :=
    case(R, [ Err(C) => Err(C)
            , Ok(P) => Ok((active.written_frame(fst(P), D, array.at(frame_order(sprite_of(fst(P), D, Sp)), At)), snd(P))) ]).

def app.frame_new_in :: app_window -> id(document) -> sprite -> result(pair(app_window, array(effect)), str).
app.frame_new_in(W, D, Sp) :=
    ( app.has_replica(W)
      -> At is view.timeline_cur(app(W), Sp) + 1,
         app.lift(W, app.frame_shown(D, id(Sp), At, cmd:frame.create(D, id(Sp), At, 1, None(), app.replica_value(W), app(W))))
      ; Err("app.replica_missing") ).

def app.frame_new :: app_window -> option(result(pair(app_window, array(effect)), str)).
app.frame_new(W) :=
    case(view.open_document(app(W)),
         [ None() => None()
         , Some(Doc) => case(view.active_sprite(app(W)),
                             [ None() => None(), Some(Sp) => Some(app.frame_new_in(W, id(Doc), Sp)) ]) ]).

def app.sprite_name :: app_window -> sprite_name.
app.sprite_name(W) := SpriteName(app.form_text(W, 50010, "Sprite")).

def app.new_sprite_default_size :: int.
app.new_sprite_default_size := 64.

def app.sprite_size :: app_window -> sprite_size.
app.sprite_size(W) := SpriteSize(app.form_int(W, 50011, app.new_sprite_default_size), app.form_int(W, 50012, app.new_sprite_default_size)).

def app.sprite_mode :: app_window -> color_mode.
app.sprite_mode(W) :=
    ( app.form_int(W, 50020, 0) == 0 -> Rgba()
    ; ( app.form_int(W, 50020, 0) == 1 -> Grayscale() ; Indexed(PaletteIndex(0)) ) ).

def app.sprite_background :: app_window -> option(pixel_value).
app.sprite_background(W) :=
    ( app.form_int(W, 50021, 0) == 0 -> None() ; Some(background(colour(session(app(W))))) ).

def app.sprite_kind :: document_kind.
app.sprite_kind := Sprite().

def app.sprite_create_step :: app_window -> array(effect) -> id(document) -> result(pair(app_window, array(effect)), str).
app.sprite_create_step(W, E, D) :=
    R is sprite.created_receipt(app(W), app.replica_value(W), app.sprite_background(W)),
    case(cmd:sprite.create(D, app.sprite_name(W), app.sprite_size(W), app.sprite_mode(W), PixelRatio(1, 1),
                           app.sprite_background(W), app.replica_value(W), app(W)),
         [ Err(C) => Err(C)
         , Ok(P) => Ok((app_window.with_app(W, active.put(fst(P), D, ActiveSelection(Some(sprite(R)), layer(R), frame(R)))),
                        array.concat(E, snd(P)))) ]).

def app.doc_activate :: app_window -> array(effect) -> id(document) -> result(pair(app_window, array(effect)), str).
app.doc_activate(W, E, D) :=
    case(cmd:document.activate(D, app(W)),
         [ Err(C) => Err(C)
         , Ok(P) => app.bound_after(app.sprite_create_step(app_window.with_app(W, fst(P)), array.concat(E, snd(P)), D), D) ]).

def app.bound_after :: result(pair(app_window, array(effect)), str) -> id(document) -> result(pair(app_window, array(effect)), str).
app.bound_after(R, D) :=
    case(R, [ Err(C) => Err(C), Ok(Q) => Ok((app.bound(fst(Q), D), snd(Q))) ]).

def app.viewed :: app_window -> id(document) -> bool.
app.viewed(W, D) := set.has(viewed(transient(W)), D).

def app.bound :: app_window -> id(document) -> app_window.
app.bound(W, D) :=
    ( app.viewed(W, D)
      -> W
      ; app_window.with_app(app_window.with_transient(W, ui_transient.with_viewed(transient(W), set.insert(viewed(transient(W)), D))),
                            viewport.fit_set(app(W))) ).

def app.doc_then_sprite :: app_window -> u64 -> array(effect) -> id(project) -> result(pair(app_window, array(effect)), str).
app.doc_then_sprite(W, Now, E, P) :=
    Name is app.sprite_doc_name(W),
    case(cmd:document.create(P, Name, app.sprite_kind(), "",
                             app.envelope(W, Now, app.document_create_command(P, Name, app.sprite_kind(), "")),
                             app.replica_value(W), app(W)),
         [ Err(C) => Err(C)
         , Ok(R) => app.doc_activate(app.spent(app_window.with_app(W, fst(R))), array.concat(E, snd(R)),
                                     document.new_id(app(W), app.replica_value(W))) ]).

def app.sprite_project :: app_state -> option(id(project)).
app.sprite_project(State) :=
    case(ws.pixel_edit.active_project(State),
         [ Some(P) => Some(P)
         , None() => ( set.size(open_projects(session(State))) > 0
                       -> Some(array.at(set.elements(open_projects(session(State))), 0))
                       ; None() ) ]).

def app.sprite_new_doc :: app_window -> u64 -> array(effect) -> result(pair(app_window, array(effect)), str).
app.sprite_new_doc(W, Now, E) :=
    case(app.sprite_project(app(W)),
         [ None() => Err("validate.project_not_open")
         , Some(P) => app.doc_then_sprite(W, Now, E, P) ]).

def app.sprite_in :: app_window -> u64 -> array(effect) -> option(document) -> result(pair(app_window, array(effect)), str).
app.sprite_in(W, Now, E, Doc) :=
    case(Doc, [ Some(D) => app.sprite_create_step(W, E, id(D))
              , None() => app.sprite_new_doc(W, Now, E) ]).

def app.sprite_submit :: app_window -> u64 -> modal_id -> result(pair(app_window, array(effect)), str).
app.sprite_submit(W, Now, M) :=
    ( app.has_replica(W) -> app.sprite_close(W, Now, M) ; Err("app.replica_missing") ).

def app.sprite_close :: app_window -> u64 -> modal_id -> result(pair(app_window, array(effect)), str).
app.sprite_close(W, Now, M) :=
    case(cmd:ui.modal_close(M, app(W)),
         [ Err(C) => Err(C)
         , Ok(P) => app.sprite_in(app_window.with_app(W, fst(P)), Now, snd(P), view.open_document(app(W))) ]).

def app.new_project_submit :: app_window -> u64 -> modal_id -> result(pair(app_window, array(effect)), str).
app.new_project_submit(W, Now, M) :=
    ( app.has_replica(W) -> app.new_project_create(W, Now, M) ; Err("app.replica_missing") ).

def app.new_project_create :: app_window -> u64 -> modal_id -> result(pair(app_window, array(effect)), str).
app.new_project_create(W, Now, M) :=
    Name is ProjectName(app.form_text(W, 50000, "Project")),
    case(cmd:project.new(Name, app.envelope(W, Now, app.project_new_command(Name)), app.replica_value(W), app(W)),
         [ Err(C) => Err(C)
         , Ok(P) => case(cmd:ui.modal_close(M, fst(P)),
                         [ Err(C) => Err(C)
                         , Ok(Q) => Ok((app.spent(app_window.with_app(W, fst(Q))), array.concat(snd(P), snd(Q)))) ]) ]).

def app.dismiss :: app_window -> modal_id -> u32 -> u32 -> option(result(pair(app_window, array(effect)), str)).
app.dismiss(W, M, Id, Button) :=
    ( Id == Button -> Some(app.lift(W, cmd:ui.modal_close(M, app(W)))) ; None() ).

def app.new_project_click :: app_window -> u64 -> modal_id -> u32 -> option(result(pair(app_window, array(effect)), str)).
app.new_project_click(W, Now, M, Id) :=
    ( Id == 50001 -> Some(app.new_project_submit(W, Now, M))
    ; app.dismiss(W, M, Id, 50002) ).

def app.sprite_form_click :: app_window -> u64 -> modal_id -> u32 -> option(result(pair(app_window, array(effect)), str)).
app.sprite_form_click(W, Now, M, Id) :=
    ( Id == 50018 -> Some(app.sprite_submit(W, Now, M))
    ; app.dismiss(W, M, Id, 50019) ).

def app.modal_click :: app_window -> u64 -> modal_state -> u32 -> option(result(pair(app_window, array(effect)), str)).
app.modal_click(W, Now, M, Id) :=
    case(kind(M), [ NewProject() => app.new_project_click(W, Now, id(M), Id)
                  , ParameterForm(C) => ( C == CommandRef("sprite.create") -> app.sprite_form_click(W, Now, id(M), Id) ; app.dismiss(W, id(M), Id, 50090) )
                  , _ => app.dismiss(W, id(M), Id, 50090) ]).

def app.click :: app_window -> u64 -> u32 -> app.click_info -> option(result(pair(app_window, array(effect)), str)).
app.click(W, Now, Id, Info) :=
    ( app.click_primary(Info)
      -> case(view.top_modal(app(W)),
              [ None() => ( Id == 42011 or Id == 42010 -> app.toolbar_press(W, Id)
                          ; app.lift_option(W, ws.pixel_edit.click(app(W), Id, app.click_mods(Info))) )
              , Some(M) => app.modal_click(W, Now, M, Id) ])
      ; None() ).

def app.toolbar_press :: app_window -> u32 -> option(result(pair(app_window, array(effect)), str)).
app.toolbar_press(W, Id) := ( Id == 42011 -> app.layer_new(W) ; ( Id == 42010 -> app.frame_new(W) ; None() ) ).

def app.click_primary :: app.click_info -> bool.
app.click_primary(Info) := case(Info, [ Mk(B, _, _, _, _) => app.button_primary(B) ]).

def app.button_primary :: app.mouse_button -> bool.
app.button_primary(B) := case(B, [ Primary() => true, _ => false ]).

def app.click_mods :: app.click_info -> app.mods.
app.click_mods(Info) := case(Info, [ Mk(_, _, M, _, _) => M ]).

def app.mods_shift :: app.mods -> bool.
app.mods_shift(M) := case(M, [ Mk(S, _, _, _) => S ]).

def app.mods_primary :: app.mods -> bool.
app.mods_primary(M) := case(M, [ Mk(_, _, P, _) => P ]).

def app.system_last :: app_state -> option(command_id).
app.system_last(State) := map.find(last_command_per_actor(session(State)), ActorId("system")).

def command_id.successor :: command_id -> command_id.
command_id.successor(C) := case(C, [ CommandId(N) => CommandId(N + 1) ]).

def app.tick_requester :: app_state -> u64 -> command_id.
app.tick_requester(State, Now) :=
    case(app.system_last(State), [ Some(C) => command_id.successor(C), None() => CommandId(1) ]).

def app.tick_command :: app_state -> u64 -> result(pair(app_state, array(effect)), str).
app.tick_command(State, Now) :=
    Id is app.tick_requester(State, Now),
    app.recorded(cmd:app.tick(Timestamp(u64.to_i64(Now)), Id, State), ActorId("system"), Id).

def app.recorded :: result(pair(app_state, array(effect)), str) -> actor_id -> command_id -> result(pair(app_state, array(effect)), str).
app.recorded(R, Actor, Id) :=
    case(R, [ Ok(P) => Ok((app.record_command(fst(P), Actor, Id), snd(P))), Err(Code) => Err(Code) ]).

def app.record_command :: app_state -> actor_id -> command_id -> app_state.
app.record_command(State, Actor, Id) :=
    app_state.with_session(State, session_state.with_last_command_per_actor(session(State), map.insert(last_command_per_actor(session(State)), Actor, Id))).

def app.routed :: app_window -> u64 -> app.event -> option(result(pair(app_window, array(effect)), str)).
app.routed(W, Now, Event) :=
    case(Event, [ Click(Id, Info) => app.click(W, Now, Id, Info)
                , MenuPick(Id) => app.lift_option(W, menu.route(app(W), Id))
                , Tick() => Some(app.lift(W, app.tick_command(app(W), Now)))
                , FieldCommitted(Id, S) => case(view.top_modal(app(W)), [ None() => app.lift_option(W, ws.pixel_edit.field_commit(app(W), Id, S)), Some(_) => None() ])
                , _ => None() ]).

def app.run :: app_window -> option(result(pair(app_window, array(effect)), str)) -> pair(app_window, array(app.command)).
app.run(W, R) :=
    case(R, [ None() => ( W, array.empty() ), Some(X) => app.after_window(W, X) ]).

def app.canvas_drawn :: tool_id -> bool.
app.canvas_drawn(T) :=
    case(T, [ Pencil() => true, Eraser() => true, Line() => true, Rectangle() => true, FilledRectangle() => true
            , Ellipse() => true, FilledEllipse() => true, PaintBucket() => true, _ => false ]).

def app.canvas_target :: app_state -> option(draw_target).
app.canvas_target(State) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(Sp) => case(view.active_layer(State),
                            [ None() => None()
                            , Some(L) => case(view.active_frame(State),
                                              [ None() => None()
                                              , Some(F) => Some(Cel(CelTarget(id(Sp), F, L))) ]) ]) ]).

def app.canvas_settings :: app_state -> tool_id -> tool_settings.
app.canvas_settings(State, T) :=
    map.get_or(tool_settings(session(State)), T, tool_settings.default(T)).

def app.canvas_sample :: int -> int -> pointer_phase -> u64 -> stroke_sample.
app.canvas_sample(X, Y, P, T) := StrokeSample(f64.of_int(X), f64.of_int(Y), 1.0, P, (0.0, 0.0), false, T).

def app.canvas_time :: u64 -> u64 -> u64.
app.canvas_time(Now, Started) := ( Now >= Started -> (Now - Started) * 1000 ; 0 ).

def app.canvas_input :: app_state -> draw_target -> tool_id -> int -> int -> stroke_input.
app.canvas_input(State, Tg, T, X, Y) :=
    StrokeInput(Tg, T, app.canvas_settings(State, T), symmetry(tool(session(State))),
                foreground(colour(session(State))), Primary(), None(),
                array.tabulate(1, I, app.canvas_sample(X, Y, Down(), 0)), false,
                shape_rotation(app.canvas_settings(State, T)), Seed(0),
                background(colour(session(State))), tiled.of_target(State, Tg)).

def app.canvas_start_tool :: app_window -> u64 -> int -> int -> tool_id -> option(canvas_stroke).
app.canvas_start_tool(W, Now, X, Y, T) :=
    case(app.canvas_target(app(W)),
         [ None() => None()
         , Some(Tg) => ( app.canvas_drawn(T) -> Some(CanvasStroke(app.canvas_input(app(W), Tg, T, X, Y), Now, X, Y, map.empty(), 0, composite.no_rect)) ; None() ) ]).

def app.canvas_start :: app_window -> u64 -> int -> int -> option(canvas_stroke).
app.canvas_start(W, Now, X, Y) :=
    case(view.top_modal(app(W)),
         [ Some(_) => None()
         , None() => app.canvas_start_tool(W, Now, X, Y, active(tool(session(app(W))))) ]).

def app.canvas_points :: canvas_stroke -> array(stroke_sample).
app.canvas_points(G) := points(input(G)).

def app.canvas_with_points :: canvas_stroke -> array(stroke_sample) -> canvas_stroke.
app.canvas_with_points(G, Pts) :=
    CanvasStroke(StrokeInput(target(input(G)), tool(input(G)), settings(input(G)), symmetry(input(G)), colour(input(G)),
                             button(input(G)), brush_body(input(G)), Pts, closed(input(G)), rotation(input(G)), seed(input(G)),
                             colour_end(input(G)), tiled(input(G))),
                 started(G), press_x(G), press_y(G), painted(G), shown(G), marked(G)).

def app.canvas_append :: canvas_stroke -> stroke_sample -> canvas_stroke.
app.canvas_append(G, S) := app.canvas_with_points(G, array.concat(app.canvas_points(G), array.tabulate(1, I, S))).

def app.canvas_last_differs :: canvas_stroke -> int -> int -> bool.
app.canvas_last_differs(G, X, Y) :=
    Last is array.at(app.canvas_points(G), array.len(app.canvas_points(G)) - 1),
    ( f64.of_int(X) \== x(Last) or f64.of_int(Y) \== y(Last) ).

def app.canvas_move :: canvas_stroke -> u64 -> int -> int -> canvas_stroke.
app.canvas_move(G, Now, X, Y) :=
    ( app.canvas_last_differs(G, X, Y) -> app.canvas_append(G, app.canvas_sample(X, Y, Move(), app.canvas_time(Now, started(G)))) ; G ).

def app.canvas_release :: canvas_stroke -> u64 -> int -> int -> canvas_stroke.
app.canvas_release(G, Now, X, Y) := app.canvas_append(G, app.canvas_sample(X, Y, Up(), app.canvas_time(Now, started(G)))).

def app.canvas_set :: app_window -> interaction_state -> app_window.
app.canvas_set(W, I) :=
    app_window.with_app(W, app_state.with_ui(app(W), ui_state.with_interaction(ui(app(W)), I))).

def app.canvas_submit :: app_window -> canvas_stroke -> option(result(pair(app_window, array(effect)), str)).
app.canvas_submit(W, G) :=
    ( app.has_replica(W) -> Some(app.lift(W, cmd:draw.stroke(target(input(G)), points(input(G)), input(G), app.replica_value(W), app(W))))
    ; Some(Err("app.replica_missing")) ).

def app.canvas_fill :: app_window -> canvas_stroke -> option(result(pair(app_window, array(effect)), str)).
app.canvas_fill(W, G) :=
    ( app.has_replica(W) ->
          Some(app.lift(W, cmd:draw.fill(target(input(G)), settings(input(G)), colour(input(G)), press_x(G), press_y(G), tiled(input(G)),
                                         FillInput(target(input(G)), settings(input(G)), colour(input(G)), button(input(G)), press_x(G), press_y(G), tiled(input(G))),
                                         app.replica_value(W), app(W))))
    ; Some(Err("app.replica_missing")) ).

def app.canvas_press :: app_window -> u64 -> int -> int -> pair(app_window, array(app.command)).
app.canvas_press(W, Now, X, Y) :=
    case(app.canvas_start(W, Now, X, Y),
         [ None() => ( W, array.empty() )
         , Some(G) => case(tool(input(G)),
                           [ PaintBucket() => app.run(app.canvas_set(W, PixelStroke(G)), app.canvas_fill(app.canvas_set(W, PixelStroke(G)), G))
                           , _ => ( app.canvas_set(W, PixelStroke(G)), array.empty() ) ]) ]).

def app.canvas_two_point :: tool_id -> bool.
app.canvas_two_point(T) :=
    case(T, [ Line() => true, Rectangle() => true, FilledRectangle() => true, Ellipse() => true, FilledEllipse() => true, _ => false ]).

def app.canvas_vertices :: canvas_stroke -> canvas_stroke.
app.canvas_vertices(G) :=
    Pts is app.canvas_points(G),
    ( app.canvas_two_point(tool(input(G))) and array.len(Pts) > 2
      -> app.canvas_with_points(G, [array.at(Pts, 0), array.at(Pts, array.len(Pts) - 1)])
    ; G ).

def app.canvas_end :: app_window -> canvas_stroke -> u64 -> int -> int -> pair(app_window, array(app.command)).
app.canvas_end(W, G, Now, X, Y) :=
    Released is app.canvas_vertices(app.canvas_release(G, Now, X, Y)),
    Cleared is app.canvas_set(app.preview_unmarked(W, G), Idle()),
    case(tool(input(G)), [ PaintBucket() => ( Cleared, array.empty() )
                         , _ => app.run(Cleared, app.canvas_submit(Cleared, Released)) ]).

def app.canvas_pointer :: app_window -> u64 -> u32 -> u32 -> bool -> pair(app_window, array(app.command)).
app.canvas_pointer(W, Now, X, Y, Down) :=
    case(interaction(ui(app(W))),
         [ PixelStroke(G) => ( Down -> ( app.canvas_moved(W, G, app.canvas_move(G, Now, X, Y)), array.empty() ) ; app.canvas_end(W, G, Now, X, Y) )
         , Idle() => ( Down -> app.canvas_press(W, Now, X, Y) ; ( W, array.empty() ) )
         , Hover(_, _) => ( Down -> app.canvas_press(W, Now, X, Y) ; ( W, array.empty() ) )
         , _ => ( W, array.empty() ) ]).

def app.startup_project_name :: project_name.
app.startup_project_name := ProjectName("Project").

def app.startup_chain :: app_window -> u64 -> result(pair(app_window, array(effect)), str).
app.startup_chain(W, Now) :=
    case(cmd:project.new(app.startup_project_name, app.envelope(W, Now, app.project_new_command(app.startup_project_name)), app.replica_value(W), app(W)),
         [ Err(C) => Err(C)
         , Ok(P) => app.sprite_new_doc(app.spent(app_window.with_app(W, fst(P))), Now, snd(P)) ]).

def app.started :: app_window -> u64 -> pair(app_window, array(app.command)).
app.started(W, Now) := app.run(W, Some(app.startup_chain(W, Now))).

def app.command_touches_disk :: app.command -> bool.
app.command_touches_disk(C) :=
    case(C, [ StorageWrite(_, _) => true, StoreAppend(_, _) => true, PickFile(_, _) => true, WriteFile(_, _, _) => true, _ => false ]).

def app.mod_has :: int -> int -> bool.
app.mod_has(Mods, Bit) := (Mods / Bit) rem 2 == 1.

def app.mod_cmd :: int -> bool.
app.mod_cmd(Mods) := app.mod_has(Mods, 2) or app.mod_has(Mods, 8).

def app.wheel_notches :: int -> int -> int.
app.wheel_notches(Unit, D) :=
    ( Unit == 0 -> ( D >= 0 -> D / 40000 ; 0 - ((0 - D) / 40000) )
    ; ( D > 0 -> max(1, (D + 500) / 1000) ; ( D < 0 -> 0 - max(1, (500 - D) / 1000) ; 0 ) ) ).

def app.has_sprite :: app_state -> bool.
app.has_sprite(State) := case(view.active_sprite(State), [ None() => false, Some(_) => true ]).

def app.modal_open :: app_state -> bool.
app.modal_open(State) := case(view.top_modal(State), [ None() => false, Some(_) => true ]).

def app.wheel_over_canvas :: app_state -> int -> int -> int -> int -> bool.
app.wheel_over_canvas(State, X, Y, Pw, Ph) :=
    app.has_sprite(State)
    and X >= view.body_x(Pw, 2) and X < view.body_x(Pw, 2) + view.body_w(Pw, 2)
    and Y >= view.body_y(Ph, view.layout_fit(State), 2) and Y < view.body_y(Ph, view.layout_fit(State), 2) + view.body_h(Ph, view.layout_fit(State), 2).

def app.wheel_zoom :: app_state -> int -> int -> int -> int -> int -> app_state.
app.wheel_zoom(State, X, Y, Pw, Ph, K) := ( K == 0 -> State ; viewport.zoomed_at(State, X, Y, Pw, Ph, K) ).

def app.wheel_state :: app_state -> int -> int -> int -> int -> int -> int -> int -> int -> app_state.
app.wheel_state(State, X, Y, Pw, Ph, Dx, Dy, Unit, Mods) :=
    ( (\+ app.wheel_over_canvas(State, X, Y, Pw, Ph)) -> State
    ; ( perspective_active(view.viewport_state(State)) -> State
      ; ( app.mod_has(Mods, 4) -> State
        ; ( app.mod_cmd(Mods) -> ( app.mod_has(Mods, 1) -> State ; app.wheel_zoom(State, X, Y, Pw, Ph, app.wheel_notches(Unit, Dy)) )
          ; ( app.mod_has(Mods, 1) -> viewport.panned(State, f64.of_int(40 * app.wheel_notches(Unit, Dy)), 0.0)
            ; ( Dx \== 0 and Dy == 0 -> viewport.panned(State, f64.of_int(0 - 40 * app.wheel_notches(Unit, Dx)), 0.0)
              ; ( Unit == 0 -> viewport.panned(State, f64.of_int(0 - Dx) / 1000.0, f64.of_int(Dy) / 1000.0)
                ; app.wheel_zoom(State, X, Y, Pw, Ph, app.wheel_notches(Unit, Dy)) ) ) ) ) ) ) ).

def app.wheel :: app_window -> int -> int -> int -> int -> int -> int -> int -> int -> app_window.
app.wheel(W, X, Y, Pw, Ph, Dx, Dy, Unit, Mods) :=
    ( app.modal_open(app(W)) -> W
    ; app_window.with_app(W, app.wheel_state(app(W), X, Y, Pw, Ph, Dx, Dy, Unit, Mods)) ).

def app.key_name :: str -> str.
app.key_name(K) :=
    ( K == "Equals" -> "Equal" ; K == "OpenBracket" -> "BracketLeft" ; K == "CloseBracket" -> "BracketRight" ; K == "Backtick" -> "Grave" ; K ).

def app.chord_text :: str -> int -> str.
app.chord_text(K, Mods) :=
    str.concat(str.concat(str.concat(( app.mod_cmd(Mods) -> "Mod+" ; "" ), ( app.mod_has(Mods, 1) -> "Shift+" ; "" )),
                          ( app.mod_has(Mods, 4) -> "Alt+" ; "" )),
               app.key_name(K)).

def app.key_tool :: app_state -> str -> option(tool_id).
app.key_tool(State, Chord) :=
    ( Chord == "B" -> Some(Pencil())
    ; Chord == "E" -> Some(Eraser())
    ; Chord == "L" -> Some(Line())
    ; Chord == "G" -> Some(PaintBucket())
    ; Chord == "U" -> Some(case(active(tool(session(State))), [ Rectangle() => FilledRectangle(), _ => Rectangle() ]))
    ; Chord == "Shift+U" -> Some(case(active(tool(session(State))), [ Ellipse() => FilledEllipse(), _ => Ellipse() ]))
    ; None() ).

def app.key_level :: str -> f64.
app.key_level(Chord) :=
    ( Chord == "1" or Chord == "Mod+1" -> 1.0 ; Chord == "2" -> 2.0 ; Chord == "3" -> 4.0 ; Chord == "4" -> 8.0
    ; Chord == "5" -> 16.0 ; Chord == "6" -> 32.0 ; 0.0 ).

def app.key_zoomed :: app_window -> str -> app_window.
app.key_zoomed(W, Chord) :=
    State is app(W),
    ( (\+ app.has_sprite(State)) -> W
    ; ( Chord == "Mod+Equal" -> app_window.with_app(W, viewport.zoomed_to(State, viewport.step_in(view.zoom_f(State), 1)))
      ; ( Chord == "Mod+Minus" -> app_window.with_app(W, viewport.zoomed_to(State, viewport.step_out(view.zoom_f(State), 1)))
        ; ( app.key_level(Chord) > 0.0 -> app_window.with_app(W, viewport.zoomed_to(State, app.key_level(Chord)))
          ; W ) ) ) ).

def app.key_chord :: app_window -> str -> bool -> pair(app_window, array(app.command)).
app.key_chord(W, Chord, Repeat) :=
    ( Chord == "Shift+N" -> ( Repeat -> ( W, array.empty() ) ; app.run(W, app.layer_new(W)) )
    ; Chord == "Alt+N" -> ( Repeat -> ( W, array.empty() ) ; app.run(W, app.frame_new(W)) )
    ; app.key_chord_tool(W, Chord, Repeat) ).

def app.key_chord_tool :: app_window -> str -> bool -> pair(app_window, array(app.command)).
app.key_chord_tool(W, Chord, Repeat) :=
    case(app.key_tool(app(W), Chord),
         [ Some(T) => ( Repeat -> ( W, array.empty() ) ; app.run(W, Some(app.lift(W, cmd:tool.select(T, false, app(W))))) )
         , None() => ( app.key_zoomed(W, Chord), array.empty() ) ]).

def app.key :: app_window -> str -> bool -> bool -> int -> pair(app_window, array(app.command)).
app.key(W, K, Pressed, Repeat, Mods) :=
    ( Pressed -> ( app.modal_open(app(W)) -> ( W, array.empty() ) ; app.key_chord(W, app.chord_text(K, Mods), Repeat) )
    ; ( W, array.empty() ) ).

def app.step :: app_window -> u64 -> app.event -> pair(app_window, array(app.command)).
app.step(W, Now, Event) := app.surfaced(W, app.previewed(app.refreshed(app.input_step(W, Now, Event)))).

def app.surface_id :: u32.
app.surface_id := 1.

def app.shown_composite :: app_window -> option(sprite_composite).
app.shown_composite(W) :=
    case(view.active_sprite(app(W)), [ None() => None(), Some(S) => view.canvas_composite(app(W), S) ]).

def app.same_size :: sprite_composite -> sprite_composite -> bool.
app.same_size(A, B) := width(size(A)) == width(size(B)) and height(size(B)) == height(size(A)).

def app.surface_patch :: sprite_composite -> app.command.
app.surface_patch(E) := SurfacePatch(app.surface_id, 0, 0, width(size(E)), height(size(E)), pixels(E)).

def app.surface_cmds :: option(sprite_composite) -> option(sprite_composite) -> array(app.command).
app.surface_cmds(Before, After) :=
    case(After,
         [ None() => case(Before, [ None() => array.empty(), Some(_) => [ SurfaceFree(app.surface_id) ] ])
         , Some(E) => case(Before,
                           [ None() => [ SurfaceAlloc(app.surface_id, width(size(E)), height(size(E)), 0), app.surface_patch(E) ]
                           , Some(E0) => ( revision(E0) == revision(E) and app.same_size(E0, E) -> array.empty()
                                         ; ( app.same_size(E0, E) -> [ app.surface_patch(E) ]
                                           ; [ SurfaceAlloc(app.surface_id, width(size(E)), height(size(E)), 0), app.surface_patch(E) ] ) ) ]) ]).

def app.surfaced :: app_window -> pair(app_window, array(app.command)) -> pair(app_window, array(app.command)).
app.surfaced(W0, P) :=
    ( fst(P), array.concat(snd(P), app.surface_cmds(app.shown_composite(W0), app.shown_composite(fst(P)))) ).

def app.surface_pixel :: i64 -> u32 -> int.
app.surface_pixel(M, N) := max(0, min(N - 1, ( M >= 0 -> M / 1000 ; 0 - ((999 - M) / 1000) ))).

def app.surface_pointer :: app_window -> u64 -> i64 -> i64 -> int -> pair(app_window, array(app.command)).
app.surface_pointer(W, Now, X, Y, Phase) :=
    case(view.active_sprite(app(W)),
         [ None() => ( W, array.empty() )
         , Some(S) => ( Phase == 3 -> ( W, array.empty() )
                      ; app.canvas_pointer(W, Now, app.surface_pixel(X, width(size(S))), app.surface_pixel(Y, height(size(S))), Phase \== 2) ) ]).

def app.refreshed :: pair(app_window, array(app.command)) -> pair(app_window, array(app.command)).
app.refreshed(P) := ( app_window.with_app(fst(P), composite.refresh(app(fst(P)))), snd(P) ).

def app.input_step :: app_window -> u64 -> app.event -> pair(app_window, array(app.command)).
app.input_step(W, Now, Event) :=
    case(Event, [ Started(E) => app.started(app_window.with_replica(W, Some(ReplicaId(1 + E rem 9223372036854775807))), Now)
                , TextChanged(Id, S) => ( app.form_put(W, Id, Text(S)), array.empty() )
                , NumberChanged(Id, N) => ( Id == 61003 -> ( app.zoom_slide(W, N), array.empty() ) ; ( app.form_put(W, Id, Number(N)), array.empty() ) )
                , FieldCommitted(Id, S) => ( Id >= 50000 and Id =< 50099 -> ( app.form_put(W, Id, Text(S)), array.empty() )
                                           ; app.run(app.form_drop(W, Id), app.routed(app.form_drop(W, Id), Now, Event)) )
                , NumberCommitted(Id, N) => ( Id >= 50000 and Id =< 50099 -> ( app.form_put(W, Id, Number(N)), array.empty() )
                                            ; app.run(app.form_drop(W, Id), app.routed(app.form_drop(W, Id), Now, Event)) )
                , Click(Id, _) => ( app.zoom_ctl(Id) -> ( app.zoom_click(W, Id), array.empty() ) ; ( app.is_toggle(W, Id) -> ( app.toggled(W, Id), array.empty() ) ; app.run(W, app.routed(W, Now, Event)) ) )
                , Choice(Id, I) => app.choice_step(W, Now, Id, I)
                , Toggled(Id, On) => app.toggle_step(W, Id, On)
                , CanvasPointer(Id, X, Y, Down, Mods) => ( Id == 60000 -> app.canvas_pointer(W, Now, X, Y, Down) ; ( W, array.empty() ) )
                , SurfacePointer(Id, X, Y, Phase, Buttons, Mods, Scale) => ( Id == 60000 -> app.surface_pointer(W, Now, X, Y, Phase) ; ( W, array.empty() ) )
                , Wheel(X, Y, Pw, Ph, Dx, Dy, Unit, Mods) => ( app.wheel(W, X, Y, Pw, Ph, Dx, Dy, Unit, Mods), array.empty() )
                , Key(K, Pressed, Repeat, Mods) => app.key(W, K, Pressed, Repeat, Mods)
                , _ => app.run(W, app.routed(W, Now, Event)) ]).

```

### 2.2a Interactive ids and their routes (WG-6872)

Every node of the frame that the user can act on (a `Button`, `IconButton`, `GlyphButton`, `Field`, `Number`, `Canvas`, and the `Entry` of a menu) carries an id, and an id nobody routes is a control that does nothing. The table below is the one list of them: each row names the id expression the view writes (the text of the first argument of the node, or of the helper that builds it), the ids the expression takes, the node, the **kind** of its route and the route.

- `command`: the event submits a command, through the definition the `Route` cell names.
- `ui-state`: the event changes only `UiTransient` (a draft, a toggle of a form); it submits no command.
- `disabled`: the node is drawn disabled (`enabled` false), so the host sends no event for it; the `Route` cell gives the reason, which is a defect to close, not a design.
- `no-op`: the event is delivered and submits no command, as the `Route` cell states with its reason.
- `menu`: the id of a menu entry, routed by `menu.route` or, for the rows that `menus-tools-window-settings-help.md` section 7 lists, a no-op.

An id expression of one integer is written `#` and matches every integer of the range of its row. `tools/routes.py --check` (a step of `tools/landing.py`) fails when a node of the view definitions has an id that no row covers, when a `command` or `ui-state` row names a definition the specification does not define, or when a `menu.route` id is no entry; `tools/routes.py --dump FILE` does the same for a view dump of the running application (`noema-app record --view-dump`): every dumped id lies in a row, and a node dumped enabled has no `disabled` row.

| Id expression | Ids | Node | Kind | Route |
|---|---|---|---|---|
| `100 + K` | 100..123 | GlyphButton, tool strip | command | `ws.pixel_edit.click`: `cmd:tool.select` of `ws.pixel_edit.slot_tool`; slot 20 (Tile draw) is drawn disabled while `ws.pixel_edit.tile_draw_enabled` is false; what the selected tool then does on the canvas is `app.canvas_pointer` (WG-6863) |
| `100 + K` | 100..123 | FaceButton, tool strip | command | `ws.pixel_edit.click` (the row above; ADR-1646 draws the strip with `FaceButton`) |
| `#` | 200..201 | Spin and Dropdown, context bar (Brush size, Ink) | disabled | no definition changes the brush size or the ink of the tool settings; drawn disabled (WG-6880) |
| `#` | 202..202 | Dropdown, context bar (Symmetry) | command | `ws.pixel_edit.choice` (`Choice`): `cmd:tool.set_symmetry` with the horizontal axis on for option 1 |
| `#` | 203..203 | Checkbox, context bar (Pixel-Perfect) | command | `ws.pixel_edit.toggled` (`Toggled`): `cmd:tool.set_settings` of the active tool's settings with `pixel_perfect` as sent |
| `#` | 204..204 | FaceButton, context bar (Tool preset) | disabled | the specification has no tool presets; drawn disabled (WG-6880) |
| `view.tab_id(K, J)` | 300..349 | Tab of a `TabStrip`, dock tab | command | `ws.pixel_edit.tab_click`: `cmd:workspace.select_tab` of the group `preset.pixel_edit.group_id(K)` |
| `#` | 20100..20100 | Number, palettes size | no-op | `NumberCommitted` is not routed: `cmd:palette.resize` reaches `palette.resized_state`, which no block defines |
| `#` | 20101..20101 | Field, palettes hex | command | `ws.pixel_edit.field_commit` (`FieldCommitted`): `cmd:palette.edit` |
| `21000 + (I - 3)` | 21000..21255 | GlyphButton, palette swatch | command | `ws.pixel_edit.swatch_click` |
| `#` | 20200..20200 | Field, layer name | no-op | `FieldCommitted` of 20200 is not routed: `cmd:layer.set_properties` reaches `layer.patched_state`, which no block defines |
| `#` | 20201..20202 | FaceButton, layer Visible and Locked | disabled | the same command, not formalised |
| `#` | 20203..20203 | Number, layer opacity | no-op | the same command, not formalised |
| `#` | 20204..20204 | Dropdown, layer blend | disabled | the same command, not formalised; blend editing is not implemented yet (WG-7010) |
| `#` | 20210..20210 | Field, document name | no-op | `cmd:document.rename` reaches `document.renamed_state`, which no block defines |
| `40000 + 2 * R`, `40001 + 2 * R` | 40000..40999 | CellButton, timeline row eye and lock | disabled | `cmd:layer.set_properties` not formalised (WG-7010) |
| `41000 + R` | 41000..41999 | CellButton, timeline row layer mode | disabled | `cmd:layer.set_properties` not formalised (WG-7010) |
| `#`, `42000 + K`, `view.timeline_bar_ad(Code)` | 42000..42031 | FaceButton, timeline toolbar (`view.timeline_button`) | command | `app.frame_new` for K 10, New frame: `cmd:frame.create` of one frame after the current one (ADR-1648); `app.layer_new` for K 11, New layer; the others are drawn disabled: K 0 to 4, transport (`cmd:frame.play` and `cmd:frame.seek` are not formalised), K 12 to 14, New group, Duplicate, Delete (their rules read the set of selected layers, which the state does not hold), K 31, Configure (its dialog is not drawn) (WG-6880) |
| `#` | 42021..42021 | Dropdown, timeline toolbar (Loop) | disabled | the loop mode belongs to `cmd:frame.play`, not formalised (WG-6880) |
| `#` | 42030..42030 | Dropdown, timeline toolbar (Zoom) | disabled | the timeline zoom of `UiState` has no command yet (WG-6880) |
| `#` | 42020..42020 | CellButton, the timeline header's name cell: Onion skin | disabled | `cmd:onion.set` has no command route yet (WG-6880) |
| `#` | 42040..42044 | CellButton: timeline header cells (42040..42042: all eyes, all locks, all modes) and the header's name cell (42043 Layer properties, 42044 expand or collapse all groups) | disabled | `cmd:layer.set_properties` not formalised (WG-7010) |
| `#`, `42100 + K` | 42100..42116 | Dropdown, the timeline toolbar's overflow button (`view.toolbar_more`, id `42100 + K` for the cut `K`) | command | a choice of entry `I` presses the control `view.timeline_more_code(Id, I)`, the `I`-th control that left the toolbar, through `app.toolbar_press` (`app.choice_step`); New frame and New layer never leave it (rule "Toolbar overflow"), so every entry is one of the disabled controls above and submits no command in this version |
| `1000000 + 1000 * R + C` | 1000000..1999999 | Region, timeline cel | command | `ws.pixel_edit.cel_click`: `cmd:selection.set` of the cel |
| `36000 + R` | 36000..36999 | Region, timeline layer row | command | `ws.pixel_edit.layer_click`: `cmd:selection.set` of the row's layer, which makes it the active layer (WG-6947, ADR-1648) |
| `#` | 50000..50099 | Field, Number and Button of the modal forms | ui-state | `app.modal_click`, `app.is_toggle` and the drafts of `UiTransient.form` (section 2.2); a button closes the modal or submits its command |
| `#` | 61000..61000 | FaceButton, viewport toolbar (Home) | ui-state | `app.zoom_click`: centres the view on the sprite at the current zoom (fit to window needs the window size, which a click does not carry: WG-6880) |
| `#` | 61001..61001 | Dropdown, viewport toolbar (Zoom) | ui-state | `app.zoom_choice` (`Choice`): the zoom of the preset |
| `#` | 61002..61002 | FaceButton, viewport toolbar (Zoom out) | ui-state | `app.zoom_click`: one step out of the zoom ladder |
| `#` | 61003..61003 | Slider, viewport toolbar (Zoom) | ui-state | `app.zoom_slide` (`NumberChanged`): the zoom ladder entry of the slider value |
| `#` | 61004..61004 | FaceButton, viewport toolbar (Zoom in) | ui-state | `app.zoom_click`: one step in |
| `#` | 60000..60000 | Surface, sprite | command | `app.surface_pointer` then `app.canvas_pointer` (`SurfacePointer`; `CanvasPointer` as before), `app.wheel` (`Wheel`) |
| `#` | 1000..18999 | Entry, menu | menu | `menu.route`; the rows it does not list are the no-op of `menus-tools-window-settings-help.md` section 7 |

### 2.3 The live stroke preview (WG-6867)

While a canvas gesture of a drawing tool is held, the canvas shows the stroke as it will be committed, and nothing is
committed until the release: no command, no history entry and no document write per pointer sample (the editors of
`tools/eidovra-spec/research-WG-6867.md` all work this way). The preview is drawn into the canvas composite of the
derived store (`architecture/incremental-computation.md` section 5.1), and the step's `app.surfaced` patches the host's surface
from the new composite (section 2.4), so the pixels never pass through the view.

- **What a step draws.** `app.step` ends with `app.previewed`, after `composite.refresh`. With a `PixelStroke` gesture
  whose points the preview has not all drawn (`shown` below the point count), it draws what is new:
  - Pencil and Brush (the incremental kind): the centre cells of each new segment, from point `shown` to the last point.
    A segment's cells depend only on its two points and on the last sample of the segment before it
    (`stroke-model.md` section 4, block `draw.centre_path`: the sample path of a segment, its floor cells and the
    Bresenham pieces between consecutive cells), so the cells of the segments drawn one by one are, in order, the
    centre path of the whole stroke (`app.segment_cells`).
  - Line, Rectangle and Filled rectangle (the shape kind): the whole shape from the press point to the last point
    (`draw.slice_cells` of the stroke with those two points, the vertices `app.canvas_vertices` commits). The shape
    drawn by the step before is put back cell by cell: the cells it painted (the keys of `painted`) are written again
    with the new shape, each one the new shape's value where the new shape paints it and the composite of the
    document where it does not (`app.preview_pixel`), so a move costs the cells of the two shapes, not a
    recomposition of the rectangle they cover (WG-6874).
  - Any other tool, and a stroke outside the first slice of `stroke-model.md` section 4.0 (`draw.cells_supported`, the strokes `cmd:draw.stroke` commits), draws no
    preview; such a stroke is committed at the release as before.
- **How a cell is drawn.** Cells are applied in path order, as the commit applies them (`stroke-model.md` section 4 step
  8). A cell outside the canvas or the selection is skipped (`draw.clip_cell`). The value of the target layer at the
  cell before the visit is the value the preview gave it earlier in the stroke (`painted`), else the cel's pixel there
  (transparent outside the cel or with no cel), and the visit gives it `ink.apply` of the stroke's ink to that value,
  canonical as `pixel_buffer.set` stores it. Then the composite pixel of each changed cell is the layer stack of
  the flattened layer walk of `composite.flat` (WG-6877) with the target layer's value replaced by the painted one (`app.over_step_with`), so the
  preview pixel is the pixel the committed stroke composes to.
- **The release.** `app.canvas_end` marks the rectangle the preview changed (`app.preview_unmarked`) before the stroke
  is submitted, so the refresh of that step recomposes it from the document: the committed pixels when the command
  succeeds (they are the preview's), the document's old pixels when it fails.
- **Consistency.** Between the press and the release the composite of the stroke's sprite holds the preview, not
  `composite.full` of the document; `composite.consistent` (REQ-PERF-067) holds whenever no `PixelStroke` is held.
- **Cost.** A pointer sample costs the cells of its segment (a few for a pointer that moves a pixel or two per sample),
  one lookup of the cel, one pass over the cels for the index, and one copy of the composite's pixel array; it does
  not grow with the stroke's length. The shape kind costs the shape's cells per sample. The release costs one
  `cmd:draw.stroke`, as before.

```noema app.preview
def app.preview_kind :: canvas_stroke -> int.
app.preview_kind(G) :=
    ( draw.cells_supported(input(G))
      -> case(tool(settings(input(G))),
              [ Pencil() => 1, Brush() => 1, Line() => 2, Rectangle() => 2, FilledRectangle() => 2, _ => 0 ])
    ; 0 ).

def app.point_at :: array(stroke_sample) -> int -> (f64, f64).
app.point_at(Pts, I) := (x(array.at(Pts, I)), y(array.at(Pts, I))).

def app.prev_cell :: array(stroke_sample) -> int -> (int, int).
app.prev_cell(Pts, I) :=
    ( I == 1 -> stroke.floor_at([app.point_at(Pts, 0)], 0)
    ; stroke.floor_at([stroke.lerp_point(array.at(Pts, I - 2), array.at(Pts, I - 1),
                                         stroke.seg_steps(array.at(Pts, I - 2), array.at(Pts, I - 1)),
                                         stroke.seg_steps(array.at(Pts, I - 2), array.at(Pts, I - 1)))], 0) ).

def app.segment_cells :: array(stroke_sample) -> int -> array((int, int)).
app.segment_cells(Pts, I) :=
    ( I == 0 -> [ stroke.floor_at([app.point_at(Pts, 0)], 0) ]
    ; stroke.centre_from(array.concat([app.prev_cell(Pts, I)],
                                      stroke.cells_of(stroke.segment_samples(array.at(Pts, I - 1), array.at(Pts, I),
                                                                             stroke.seg_steps(array.at(Pts, I - 1), array.at(Pts, I)), 1), 0)),
                         1) ).

def app.with_segment_cells :: array(stroke_sample) -> array((int, int)) -> int -> array((int, int)).
app.with_segment_cells(Pts, Acc, I) := array.concat(Acc, app.segment_cells(Pts, I)).

def app.shown_count :: canvas_stroke -> int.
app.shown_count(G) := shown(G).

def app.not_shown :: int -> int -> bool.
app.not_shown(S, J) := J >= S.

def app.new_cells :: canvas_stroke -> array((int, int)).
app.new_cells(G) :=
    Pts is app.canvas_points(G),
    ( app.preview_kind(G) == 1
      -> array.fold(app.with_segment_cells(Pts), stroke.no_cells, array.filter(app.not_shown(app.shown_count(G)), array.range(0, array.len(Pts))))
    ; draw.slice_cells(input(app.canvas_with_points(G, [array.at(Pts, 0), array.at(Pts, array.len(Pts) - 1)]))) ).

def app.value_rgba :: pixel_value -> palette -> color_mode -> rgba8.
app.value_rgba(V, P, M) :=
    case(V, [ Rgba(Px) => Px
            , Gray(Gr) => colour.gray_to_rgba(Gr)
            , Indexed(I) => case(M, [ Indexed(T) => colour.indexed_to_rgba(I, P, T)
                                    , _ => Rgba8(0, 0, 0, 0) ]) ]).

def app.cel_value :: sprite -> cel -> int -> int -> pixel_value.
app.cel_value(Sp, WC, X, Y) :=
    Img is draw.image_of(Sp, WC),
    BX is X - x(position(WC)),
    BY is Y - y(position(WC)),
    ( BX >= 0 and BY >= 0 and BX < width(Img) and BY < height(Img) -> ras.pixel_at(Img, BX, BY) ; ras.empty_value(mode(Img)) ).

def app.layer_value :: sprite -> draw_target -> map(position, pixel_value) -> int -> int -> pixel_value.
app.layer_value(Sp, T, Painted, X, Y) :=
    case(map.find(Painted, Position(X, Y)),
         [ Some(V) => V
         , None() => case(draw.write_cel(Sp, T), [ None() => ras.empty_value(colour_mode(Sp)), Some(WC) => app.cel_value(Sp, WC, X, Y) ]) ]).

def app.paint_cell :: sprite -> draw_target -> ink_params -> map(position, pixel_value) -> (int, int) -> map(position, pixel_value).
app.paint_cell(Sp, T, Ps, Painted, Cell) :=
    case(Cell, [ Mk(X, Y) => ( draw.clip_cell(Sp, Cell)
                               -> map.insert(Painted, Position(X, Y), colour.canonical_pixel(ink.apply(Ps, app.layer_value(Sp, T, Painted, X, Y))))
                               ; Painted ) ]).

def app.leaf_with :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> id(layer) -> pixel_value -> rgba8 -> id(layer) -> rgba8.
app.leaf_with(S, Look, Fr, X, Y, Lt, V, Bk, L) :=
    ( L == Lt
      -> case(map.find(layers(S), L),
              [ None() => Bk
              , Some(Lay) => ras.flatten_step(Bk, visible(flags(Lay)), app.value_rgba(V, palette(S), colour_mode(S)),
                                              case(composite.lookup(S, Look, L, Fr), [ None() => 255, Some(C) => opacity(C) ]),
                                              opacity(Lay), blend(Lay)) ])
    ; composite.leaf_over(S, Look, Fr, X, Y, Bk, L) ).

def app.over_step_with :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> id(layer) -> pixel_value -> array(rgba8) -> (int, id(layer)) -> array(rgba8).
app.over_step_with(S, Look, Fr, X, Y, Lt, V, Stk, Ev) :=
    N is array.len(Stk),
    case(Ev,
         [ Mk(Kind, L) =>
             ( Kind == 1 -> array.concat(Stk, [Rgba8(0, 0, 0, 0)])
             ; Kind == 2 -> ( N >= 2
                              -> array.concat(array.tabulate(N - 2, K, array.at(Stk, K)),
                                              [composite.group_over(S, array.at(Stk, N - 2), array.at(Stk, N - 1), L)])
                              ; Stk )
             ; ( N >= 1
                 -> array.concat(array.tabulate(N - 1, K, array.at(Stk, K)),
                                 [app.leaf_with(S, Look, Fr, X, Y, Lt, V, array.at(Stk, N - 1), L)])
                 ; Stk ) ) ]).

def app.painted_pixel :: sprite -> map((id(layer), id(frame)), id(cel)) -> array((int, id(layer))) -> id(frame) -> id(layer) -> int -> int -> pixel_value -> u32.
app.painted_pixel(S, Ix, Evs, Fr, Lt, X, Y, V) :=
    Stk is array.fold(app.over_step_with(S, Some(Ix), Fr, X, Y, Lt, V), [Rgba8(0, 0, 0, 0)], Evs),
    composite.pack(array.at(Stk, array.len(Stk) - 1)).

def app.preview_pixel :: sprite -> map((id(layer), id(frame)), id(cel)) -> array((int, id(layer))) -> id(frame) -> id(layer) -> map(position, pixel_value) -> (int, int) -> u32.
app.preview_pixel(S, Ix, Evs, Fr, Lt, Painted, Cell) :=
    case(Cell, [ Mk(X, Y) =>
        case(map.find(Painted, Position(X, Y)),
             [ None() => composite.pixel_events(S, Ix, Evs, Fr, X, Y)
             , Some(V) => app.painted_pixel(S, Ix, Evs, Fr, Lt, X, Y, V) ]) ]).

def app.cell_rect :: (int, int) -> raster_rect.
app.cell_rect(Cell) := case(Cell, [ Mk(X, Y) => RasterRect(X, Y, 1, 1) ]).

def app.with_cell_rect :: raster_rect -> (int, int) -> raster_rect.
app.with_cell_rect(R, Cell) := composite.rect_union(R, app.cell_rect(Cell)).

def app.put_pixel :: sprite -> map((id(layer), id(frame)), id(cel)) -> array((int, id(layer))) -> id(frame) -> id(layer) -> map(position, pixel_value) -> array(u32) -> (int, int) -> array(u32).
app.put_pixel(S, Ix, Evs, Fr, Lt, Painted, Px, Cell) :=
    case(Cell, [ Mk(X, Y) => array.set(Px, Y * width(size(S)) + X, app.preview_pixel(S, Ix, Evs, Fr, Lt, Painted, Cell)) ]).

def app.drawn_cells :: sprite -> array((int, int)) -> array((int, int)).
app.drawn_cells(S, Cells) := array.filter(draw.clip_cell(S), Cells).

def app.preview_into :: app_state -> canvas_stroke -> sprite -> id(document) -> array((int, int)) -> map(position, pixel_value) -> app_state.
app.preview_into(State, G, S, D, Cells, Painted) :=
    Dv is derived(State),
    K is CompositeKey(D, id(S)),
    case(map.find(composites(Dv), K),
         [ None() => State
         , Some(E) =>
             case(target(input(G)),
                  [ Override(_, _, _) => State
                  , Cel(Tc) =>
             ( frame(E) == frame(Tc) and size(E) == size(S) and array.len(Cells) > 0
               -> Ix is composite.cel_index(S),
                  Evs is composite.events(S),
                  Fr is frame(Tc),
                  Lt is layer(Tc),
                  G2 is composite_revision(Dv) + 1,
                  app_state.with_derived(State, derived_store.with_composites(Dv,
                      map.insert(composites(Dv), K,
                                 SpriteComposite(branch(E), frame(E), size(E),
                                                 array.fold(app.put_pixel(S, Ix, Evs, Fr, Lt, Painted), pixels(E), Cells),
                                                 dirty(E), G2,
                                                 array.fold(app.with_cell_rect, composite.no_rect, Cells))),
                      G2))
             ; State ) ]) ]).

def app.position_cell :: position -> (int, int).
app.position_cell(P) := (x(P), y(P)).

def app.preview_in :: app_state -> canvas_stroke -> sprite -> pair(app_state, canvas_stroke).
app.preview_in(State, G, S) :=
    T is target(input(G)),
    Kind is app.preview_kind(G),
    Base is ( Kind == 1 -> painted(G) ; map.empty() ),
    Cells is app.drawn_cells(S, app.new_cells(G)),
    Painted is array.fold(app.paint_cell(S, T, draw.ink_template(State, input(G))), Base, Cells),
    Written is ( Kind == 1 -> Cells ; array.concat(Cells, array.map(app.position_cell, map.keys(painted(G)))) ),
    ( case(target.holder(State, T), [ None() => State, Some(Doc) => app.preview_into(State, G, S, id(Doc), Written, Painted) ]),
      CanvasStroke(input(G), started(G), press_x(G), press_y(G), Painted,
                   array.len(app.canvas_points(G)),
                   array.fold(app.with_cell_rect, marked(G), Cells)) ).

def app.preview_stroke :: app_state -> canvas_stroke -> pair(app_state, canvas_stroke).
app.preview_stroke(State, G) :=
    case(target.sprite(State, target(input(G))), [ None() => ( State, G ), Some(S) => app.preview_in(State, G, S) ]).

def app.previewed :: pair(app_window, array(app.command)) -> pair(app_window, array(app.command)).
app.previewed(P) :=
    W is fst(P),
    case(interaction(ui(app(W))),
         [ PixelStroke(G) => ( app.preview_kind(G) > 0 and app.shown_count(G) < array.len(app.canvas_points(G))
                               -> R is app.preview_stroke(app(W), G),
                                  ( app_window.with_app(W, app_state.with_ui(fst(R), ui_state.with_interaction(ui(fst(R)), PixelStroke(snd(R))))),
                                    snd(P) )
                               ; P )
         , _ => P ]).

def app.preview_marked :: app_window -> canvas_stroke -> app_window.
app.preview_marked(W, G) :=
    T is target(input(G)),
    ( composite.rect_empty(marked(G)) -> W
    ; case(target.holder(app(W), T),
           [ None() => W
           , Some(Doc) => case(target.sprite(app(W), T),
                               [ None() => W
                               , Some(S) => app_window.with_app(W, app_state.with_derived(app(W),
                                                composite.mark(derived(app(W)), id(Doc), id(S), marked(G)))) ]) ]) ).

def app.preview_unmarked :: app_window -> canvas_stroke -> app_window.
app.preview_unmarked(W, G) := app.preview_marked(W, G).

def app.canvas_moved :: app_window -> canvas_stroke -> canvas_stroke -> app_window.
app.canvas_moved(W, G0, G) := app.canvas_set(W, PixelStroke(G)).
```

### 2.4 The canvas surface (WG-6874)

The pixels of the canvas are not part of the frame. The host keeps them as surface `app.surface_id` (Noema `std.ui`
surfaces, `docs/design/app-runtime.md` section 6), and `app.step` writes it: `app.surfaced` compares the composite of the
active sprite's active frame before the step (`app.shown_composite` of the window the step started from) with the one
after it, and appends to the step's commands `SurfaceAlloc` and a whole `SurfacePatch` when a composite appears or its
size changes, a whole `SurfacePatch` when its revision changes, and `SurfaceFree` when it goes away; an unchanged
composite (the same revision, unique in the store) sends nothing. So the surface is always the composite of the
committed window (a step that fails runs none of its commands and keeps the window). The view shows it with a
`Surface` node (`frontend/viewport/state.md` section 10), and a press on it, every pointer sample while it is held and
the release arrive as `SurfacePointer(60000, X, Y, Phase, Buttons, Mods, Scale)` with `X`, `Y` in thousandths of a
sprite pixel: `app.surface_pointer` takes the pixel (`floor(X / 1000)`, clamped to the sprite as the `Canvas` node did)
and hands the press (`Phase` 0), the moves (1) and the release (2) to `app.canvas_pointer`; a hover (3) does nothing.

The pixel editor draws no layer thumbnails: they were surfaces of the layer hierarchy panel's rows, and the timeline,
which is the layer list since ADR-1648, shows a cel as a dot in its grid, not as a picture.

## 3. The effect boundary

The runner executes effects in list order (ADR-0106):

| Effect | Native executor | Browser executor | Concurrency |
|---|---|---|---|
| `Store` | `eidovra-store-fs` | `eidovra-store-opfs` | sequential |
| `Job` | `eidovra-jobs` pool | `eidovra-jobs` worker pool | concurrent, bounded by `JOB_WORKERS_MAX` |
| `CancelJob` | `eidovra-jobs` | `eidovra-jobs` | sequential |
| `Gpu` | `eidovra-gpu` | `eidovra-gpu` | sequential |
| `Clipboard`, `WriteFiles`, `PickFile`, `OpenExternal` | `eidovra-platform-native` | `eidovra-platform-web` | sequential |
| `Timer` | `TimerAdapter` | `TimerAdapter` | sequential |
| `Notify` | `eidovra-ui` | `eidovra-ui` | sequential |
| `Emit` | event bus (domain-events.md) | event bus | sequential |
| `Log` | boundary log sink | boundary log sink | sequential |
| `Sync` | `eidovra-sync` (HTTPS to the configured service origin, ADR-1602) | `eidovra-sync` over `fetch` to the same origin | sequential |

Ordering rules:

1. A synchronous effect starts only after the previous one returned.
2. A `Job` effect is handed to the pool and the runner continues with the next effect without
   waiting for the job. Only `Job` effects run concurrently (ADR-0106).
3. A `CancelJob` effect is sent after any earlier `Job` effect of the same list; the pool guarantees
   the cancel flag is visible before the next step of that job starts.
4. An effect that fails returns `EffectResult` with `Err`. An executor that would panic is a defect. On
   native, the executor's `catch_unwind` converts the panic to an `EffectFailure` with code
   `err:effect.executor_fault` (defence in depth). On `wasm32-unknown-unknown`, which cannot catch panics,
   the runner validates executor outputs before using them and converts unexpected conditions to
   `EffectFailure`. A panic that does occur aborts the module: it is an unrecoverable fault, the page
   logs it, and the application reloads from the last saved revision of each open document (PER). A panic
   never changes state partially, because state is replaced only by `apply` on `Ok`.

Results of synchronous effects re-enter through the inbox in the order their executors finish, which is
the order of the list. Results of jobs re-enter in completion order (REQ-ARCH-077).

## 4. Quit

`cmd:app.quit` sets `quit_requested`. The host loop checks `qry:app.status` after applying each batch
of inputs and, when `quit_requested` is true, finishes the current frame, waits for the runner's current
`run` to return, flushes the `Store` effects of that run (they were executed inside `run`, so none is
queued after `apply` returns), and exits. Job results that arrive after quit are discarded. The core never
calls `std::process::exit` or any exit API (REQ-ARCH-036).

## 5. Wake-ups

`armed_wake` (state-model S7) is the only wake the core asks for. It is a function of state (ADR-0121): the
minimum of the timers and of the `WakeSource` values. `TimerRequest::WakeAt(t)` causes the `TimerAdapter` to
schedule a single wake for host time `t`. When the wake is due, the adapter reads the host clock to get
`now`. If `now < t`, it re-arms the wake for `t` and does not submit. Otherwise it submits
`cmd:app.tick{now}` with that `now`, as a system input. `Cancel` removes the scheduled wake and is emitted only when no
owner contributes a wake (state-model §2.4, ADR-0149). So a tick is never submitted before its wake time.

**The timer contract** (DEF-ARCH-R1-905). It has three parts, and every platform document cites this section for them:
(a) submission rule: a tick is submitted only when the host clock reads `now >= t`, so never early; (b) delivery rule:
a wake armed for `t` delivers at or after `t` (REQ-ARCH-073); (c) measured bounds: the native 99th-percentile lateness
is 2 ms (AC-ARCH-073.1, AC-ARCH-073.3), and the browser 99th-percentile lateness is 10 ms (AC-ARCH-073.2).

| Host | Wake mechanism | Requested resolution | Measured bound |
|---|---|---|---|
| Native | Scheduled wake through the event loop (`eframe` `request_repaint_after` for the window; headless: `recv_timeout` on the inbox) | 1 ms | delivery at or after `t`, and within `[t, t + 2 ms]` for 99 % of wakes (REQ-ARCH-073) |
| Browser | `setTimeout` created by `eidovra-platform-web` through `web-sys` | 1 ms; the browser clamps nested timers to at least 4 ms | never before `t` (re-armed by the adapter); 99 % within `[t, t + 10 ms]` (AC-ARCH-073.2) |
| Headless | `recv_timeout` on the inbox | 1 ms | the native bound (AC-ARCH-073.3) |

`platforms/requirements.md` REQ-PLAT-018 must cite this section, and its browser bound (AC-PLAT-018.2, 16 ms) is replaced
by the 10 ms bound above (DEF-PLAT-R3-120). The native bound is 2 ms in both documents.

A wake that fires late delivers `Tick{now}` with the actual `now`; the core clamps a backwards clock
(commands.md `app.tick` step 1) and fires every due key in key order (REQ-ARCH-033).

## 6. Host loops

### 6.1 Native (eframe)

Each eframe `update` call performs exactly these steps, in order:

1. Drain the inbox: `apply` every `RuntimeInput` present at the start of the step, in order. The drain stops at a large `cmd:txn.apply` (more than `UI_INLINE_TXN_COMMANDS_MAX` sub-commands), which runs in the off-frame turn of §2.1.
2. Build the frame: the host (the composition root, `eidovra-app-native`) builds the `HostSnapshot` from its own data
   and calls the UI frame function with `&AppState` (a shared borrow of the runtime's current
   value), `&HostSnapshot` and the UI's own state (ADR-0108, ADR-0128). The read path is therefore: `&AppState` →
   `eidovra_view::view_*(&AppState)` → view model → egui (ADR-0123, rulings-r1 R1.2). The frame names `AppState`, the items of `eidovra_view` and the
   `eidovra_ui_model::HostSnapshot` item (with its field types through the re-export, crate-graph §3.2, ADR-0144 point 2) only; it never reads the runtime directly, and it never calls `query` to build a frame.
   `eidovra-ui-model` does not name `AppState`, which keeps the crate graph acyclic (crate-graph §3.1).

### type:HostSnapshot

- **Owner:** ARCH

```rust
pub struct HostSnapshot {
    pub frame_timings: FrameTimings,          // PERF type: the window of at most PERF_WINDOW_FRAMES FrameSample values, oldest first (ADR-0147); the performance panel reads it here, no query returns it
    pub sampler_heartbeat: Option<Timestamp>, // PERF type or host clock value of the last sampler tick
    pub endpoint: Option<SmolStr>,            // MCP type: the listening endpoint, when served
    pub pairing: PairingStatus,               // SEC type: pairing and token state, never the token itself
}
```

`HostSnapshot` is the boundary-status channel (DEF-ARCH-R1-300, ADR-0128). The type lives in `eidovra-ui-model`
(ADR-0144), which `eidovra-runtime` does not depend on, so `eidovra-runtime` neither names nor builds it. The host
(the composition roots `eidovra-app-native` and `eidovra-app-web`) builds it from the host's own data, names it through
the `eidovra-ui` re-export, and passes it to the frame function only. It is never a field of `AppState`, is not
persisted, is not in the conformance state hash, and no `query` reads it, because `query` is a pure function
of `AppState` (REQ-ARCH-050). Panels that display these values read `HostSnapshot`. Each field's type is
owned by the area named in its comment.
3. Run egui. The frame function returns `UiOutput { commands: Vec<CommandEnvelope> }`; each envelope (ActorId
   `user`, ReplicaId from the installation, next CommandId) is pushed as `RuntimeInput::Submit` to the inbox.
4. Drain the inbox again, so that commands from this frame apply before the next frame begins.
5. If `quit_requested`, close the window (§4).

Input events that have no command meaning (pointer hover, focus) never reach the inbox.

### 6.2 Browser (eframe web)

The same steps as §6.1 run inside the `requestAnimationFrame` callback that eframe's web backend
provides. Worker messages (job results, store completions from the OPFS adapter) enter the inbox from
the main thread's message handler and are applied at step 1 of the next callback. The browser never
blocks on a worker.

### 6.3 Headless (CLI and MCP stdio)

The headless loop blocks on the inbox with `recv_timeout(next_wake)`, where `next_wake` is the wake
time armed by the core minus the host clock, and runs `apply` for each input. MCP requests arrive as
`RuntimeInput::Submit` or `RuntimeInput::Query` from the MCP host transport (`eidovra-mcp-host`), each with
the reply that the transport awaits. Batch files (`eidovra batch`) are read in order and submitted as one `txn.apply` per file.

### 6.4 MCP from the browser

A browser session does not host MCP. Requests arrive from the native host process (ADR-0010) through
`eidovra-mcp-bridge` as `RuntimeInput` values on the same inbox. The bridge checks the pairing token
before creating any `RuntimeInput` (security).

## 7. Requirements

### REQ-ARCH-070 — One writer per process
- **Statement:** `AppState` is replaced only by `Runtime::apply` in `eidovra-runtime`, and only with the result of `transition`.
- **Priority:** must

#### AC-ARCH-070.1 — Static check
- **Criterion:** archlint finds zero assignments to `AppState` or `session` fields outside `Runtime::apply` in the workspace. Zero hits.
- **Verification:** static-analysis (TEST-ARCH-070)
- **Class:** exact

### REQ-ARCH-071 — Inputs apply in arrival order
- **Statement:** Inputs are applied in the order they entered the inbox, and a command submitted during a frame applies before the next frame.
- **Priority:** must

#### AC-ARCH-071.1 — Order preserved
- **Criterion:** For 10 000 random interleavings of 3 producers, the sequence of applied command ids equals the inbox order. Zero violations.
- **Verification:** property (TEST-ARCH-071)
- **Class:** exact

#### AC-ARCH-071.2 — Frame ordering
- **Criterion:** A widget command submitted during frame N is applied before frame N+1 builds its UI, verified by a headless frame driver over 1000 frames. Zero violations.
- **Verification:** ui-interaction (TEST-ARCH-072)
- **Class:** exact

### REQ-ARCH-072 — Rejections never enter state
- **Statement:** A rejected envelope leaves state unchanged, is returned to its submitter as `Outcome::Rejected`, and is not recorded in `diag`.
- **Priority:** must

#### AC-ARCH-072.1 — Rejection leaves diag empty
- **Criterion:** 1000 rejected commands leave `diag.records` length and `derived` hash unchanged, and each returns `Outcome::Rejected` with the command's code. Zero violations.
- **Verification:** unit (TEST-ARCH-073)
- **Class:** exact

#### AC-ARCH-072.2 — Create routes refused before the replica is set
- **Criterion:** For each create route (`cmd:project.new`, `cmd:document.create`, `cmd:sprite.create`, `cmd:layer.create`) submitted to a window whose replica is `None`, `app.step` returns no command other than `LogWrite(err:app.replica_missing)`, and the window state is unchanged. Zero violations.
- **Verification:** unit (TEST-ARCH-073)
- **Class:** exact

### REQ-ARCH-073 — Timer wakes are delivered on time
- **Statement:** A wake armed for host time `t` submits `app.tick` at or after `t`, never earlier, on every host of §5.
- **Priority:** must

#### AC-ARCH-073.1 — Native wake accuracy
- **Criterion:** On the native reference host, 1000 wakes armed 100 ms ahead deliver `Tick` values, none earlier than `t`, and at least 99 % within `[t, t + 2 ms]` (the 2 ms bound equals REQ-PLAT-018; the 1 % is for scheduler preemption). Zero early deliveries. Measured, not estimated.
- **Verification:** perf-regression (TEST-ARCH-074)
- **Class:** approximate

#### AC-ARCH-073.2 — Browser wake accuracy
- **Criterion:** On the browser reference configuration, 1000 wakes armed 100 ms ahead deliver `Tick` values no earlier than `t` (zero exceptions) and within `[t, t + 10 ms]` for at least 99 % of wakes; the 10 ms bound covers the 4 ms nested-timer clamp of §5 plus scheduling. Measured.
- **Verification:** perf-regression (TEST-ARCH-078)
- **Class:** approximate

#### AC-ARCH-073.3 — Headless wake accuracy
- **Criterion:** On the headless reference host, the criterion of AC-ARCH-073.1 holds with the same tolerances.
- **Verification:** perf-regression (TEST-ARCH-079)
- **Class:** approximate

### REQ-ARCH-074 — Dry run never reaches the runner
- **Statement:** A `DryRun` envelope never calls `EffectRunner::run`.
- **Priority:** must

#### AC-ARCH-074.1 — Runner count zero
- **Criterion:** A counting runner records zero calls after 1000 dry-run envelopes through `apply`. Zero violations.
- **Verification:** unit (TEST-ARCH-044)
- **Class:** exact

### REQ-ARCH-075 — No exit or blocking in the core loop
- **Statement:** `apply` returns after `transition` and `run` return; it never blocks on a job result.
- **Priority:** must

#### AC-ARCH-075.1 — Job-independence
- **Criterion:** A runner that hands each job to a pool whose job never completes still lets `apply` finish for 1000 subsequent envelopes, because `run` returns after handing off each job (ordering rule 2). Zero blocked applies.
- **Verification:** integration (TEST-ARCH-075)
- **Class:** exact

#### AC-ARCH-075.2 — Start-up opens a blank document without touching a disk (WG-6851)
- **Criterion:** After the `Started` event on `app.init`, the window has an open project and an active document whose active sprite is `app.new_sprite_default_size` x `app.new_sprite_default_size`, and the commands of that step include none for which `app.command_touches_disk` holds. The first presented frame is `view` of `app.init` or of the state after this step, and neither reads a file.
- **Verification:** unit (TEST-ARCH-075)
- **Class:** exact

```formal
statement := holds(array.all(snd(app.started(app_window.with_replica(app.init, Some(ReplicaId(1))), 0)), C => \+ app.command_touches_disk(C)))
    & holds(case(view.active_sprite(app(fst(app.started(app_window.with_replica(app.init, Some(ReplicaId(1))), 0)))),
                 [ Some(Sp) => size(Sp) == SpriteSize(app.new_sprite_default_size, app.new_sprite_default_size), None() => false ])).
evidence := [concrete, concrete].
```

#### AC-ARCH-075.3 — The default size of a new sprite is 64 x 64 (WG-6975, ADR-1644)
- **Criterion:** `app.new_sprite_default_size` is 64, the size the New sprite form uses when its width and height drafts are empty is 64 x 64, and the sprite that the `Started` step creates is 64 x 64.
- **Verification:** unit (TEST-ARCH-075)
- **Class:** exact

```formal
statement := holds(app.new_sprite_default_size == 64)
    & holds(app.sprite_size(app.init) == SpriteSize(64, 64))
    & holds(case(view.active_sprite(app(fst(app.step(app.init, 0, Started(1))))),
                 [ Some(Sp) => size(Sp) == SpriteSize(64, 64), None() => false ])).
evidence := [concrete, concrete, concrete].
```

```noema app.start_up_fit
def app.launched :: app_window.
app.launched := fst(app.step(app.init, 0, Started(1))).

def app.active_doc_id :: app_window -> option(id(document)).
app.active_doc_id(W) := active_document(session(app(W))).
```

#### AC-ARCH-075.4 — The first view of a document is Fit; re-activation keeps the view (WG-6975, ADR-1644)
- **Criterion:** After the `Started` step the viewport of the window is in Fit (`zoom_fit`), and the start-up document is the one member of `UiTransient.viewed`. After the user zooms to the scale 3 (`zoom_fit` ends) and the same document is activated again (`app.bound`), the zoom is the scale 3, `zoom_fit` is false and the target is unchanged. After `viewport.fit_set` the viewport is in Fit again. Zero differences.
- **Verification:** unit (TEST-ARCH-075)
- **Class:** exact

```formal
statement := holds(zoom_fit(view.viewport_state(app(app.launched))) and set.size(viewed(transient(app.launched))) == 1)
    & holds(case(app.active_doc_id(app.launched),
                 [ Some(D) => view.zoom_f(app(app.bound(app_window.with_app(app.launched, viewport.zoomed_to(app(app.launched), 3.0)), D))) == 3.0
                              and (\+ zoom_fit(view.viewport_state(app(app.bound(app_window.with_app(app.launched, viewport.zoomed_to(app(app.launched), 3.0)), D)))))
                 , None() => false ]))
    & holds(zoom_fit(view.viewport_state(viewport.fit_set(viewport.zoomed_to(app(app.launched), 3.0))))).
evidence := [concrete, concrete, concrete].
```

### REQ-ARCH-076 — Effect ordering and concurrency rules hold
- **Statement:** The ordering rules 1 to 4 of §3 hold: synchronous effects run in list order, only `Job` effects run concurrently, a `CancelJob` follows the earlier jobs of its list, and an executor fault becomes an `EffectFailure`.
- **Priority:** must

#### AC-ARCH-076.1 — Recording runner
- **Criterion:** A recording runner whose synchronous effects are observed in list order for 1000 random effect lists, whose job effects are started in list order, and whose `CancelJob` is observed after the earlier jobs of the list. Zero violations.
- **Verification:** unit (TEST-ARCH-077)
- **Class:** exact

#### AC-ARCH-076.2 — Executor fault is data
- **Criterion:** An executor that panics on native yields an `EffectResult` with `err:effect.executor_fault` and no state change beyond the removal from `effects_in_flight`. 100 of 100 injected faults.
- **Verification:** unit (TEST-ARCH-077)
- **Class:** exact

### REQ-ARCH-077 — Job results are applied in any completion order
- **Statement:** A job result is applied whatever its position in completion order, because results carry system actor ids and are exempt from check 4 of transition.md §2.1 (ADR-0118).
- **Priority:** must

#### AC-ARCH-077.1 — Out-of-order completion
- **Criterion:** For 1000 jobs whose results are submitted in a random permutation, every result is applied (no `err:app.stale_command_id`), and every job reaches `Done`. Zero losses over 100 permutations.
- **Verification:** property (TEST-ARCH-068)
- **Class:** exact

#### AC-ARCH-077.2 — System inputs pass authorize
- **Criterion:** A runner `cmd:effect.result` and a timer `cmd:app.tick`, both under the actor `system`, pass `authorize` (transition.md §2.4) and are applied; the same two commands under an actor of trust `Agent`, `Human` (`cli`, `sdk`) or none return `err:permission.denied`. 4 of 4 refusals and 2 of 2 applications.
- **Verification:** unit (TEST-ARCH-068)
- **Class:** exact

#### AC-ARCH-077.3 — The reserved actor is refused to hosts
- **Criterion:** A host submission (UI, MCP or CLI) whose envelope names the actor `system` returns `Outcome::Rejected(err:app.invalid_envelope)` with `details.field == "actor"`, an envelope with `id == 0` returns the same code with `field == "id"`, and one with an invalid `replica` returns it with `field == "replica"`; state is unchanged in all three. 3 of 3 cases.
- **Verification:** unit (TEST-ARCH-083)
- **Class:** exact

### REQ-ARCH-078 — The inbox is bounded and host submissions are refused, not dropped
- **Statement:** At most `INBOX_MAX = 1024` host submissions are pending; a further host submission is refused with `err:app.inbox_full`, and system inputs are never dropped.
- **Priority:** must

#### AC-ARCH-078.1 — Refusal at the bound
- **Criterion:** With 1024 host submissions pending, the 1025th returns `Outcome::Rejected(err:app.inbox_full)` with `details.limit == 1024`, and no pending input is lost. System inputs submitted during the same period are all applied. Zero violations.
- **Verification:** unit (TEST-ARCH-083)
- **Class:** exact

### REQ-ARCH-079 — The browser failure path is defined
- **Statement:** On `wasm32-unknown-unknown` every executor output is validated before use, and an unexpected condition becomes an `EffectFailure`; a panic is an unrecoverable fault that reloads from the last saved revision (§3 rule 4).
- **Priority:** must

#### AC-ARCH-079.1 — Validation converts faults
- **Criterion:** For 100 injected malformed executor outputs in the browser build's test harness, each becomes an `EffectResult` failure, and none reaches `apply` as a panic. Zero violations.
- **Verification:** unit (TEST-ARCH-084)
- **Class:** exact

## 8. Invariants

### INV-ARCH-010 — Every state change has a recorded command
- **Statement:** Every change of `AppState` between two runtime steps is the result of exactly one successful envelope, in inbox order; replaying the envelope log from the initial state reproduces the final state's canonical hash.
- **Verification:** replay (TEST-ARCH-076)

## 9. Platform, security, testing

- Platform: the same `apply` on every host. Hosts differ only in the sources of inputs and in §5 wakes (table of §5).
- Security: the core authorizes every command in `authorize` (transition.md §2.4, ADR-1000) and every query
  in `query` (queries.md §1, rulings-r1 R2.2). The host edge may refuse an envelope earlier, for transport
  reasons only; it never grants what the core refuses.
- Testing: TEST-ARCH-070 to TEST-ARCH-084 in [tests.md](tests.md).

## 10. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-070 to REQ-ARCH-079 in §7.
