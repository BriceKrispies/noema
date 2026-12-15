# ui:ws.physics_experimentation — Physics experimentation workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-720..729. Mockup: [../mockups/physics-experimentation.svg](../mockups/physics-experimentation.svg).

## 1. Purpose

Configure the physical description of an asset (bodies, colliders, constraints, materials), then experiment: run a live sandbox at the fixed step rate, push it with forces, wind and collider motion, record the run, replay it with checkpoint verification, and bake channels for export or animation. The workspace separates two things the physics domain keeps apart: the physical description, which is document state and undoable (`physics.*`), and the sandbox, which is session state (`sim.*`) and never enters the history.

## 2. Default panel arrangement

The default tree of this workspace is `preset(physics_experimentation)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `H[a=280, b=*]`, `V[a=560, b=*]`, holding the group `ui:panel.physics_bodies`, `ui:panel.document_hierarchy` above the group `ui:panel.force_fields`, `ui:panel.asset_browser`; the centre column `V[a=*, b=240]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.sim_timeline`, `ui:panel.log`; and the right dock `H[a=*, b=340]`, `V[a=480, b=*]`, holding the group `ui:panel.physics_params`, `ui:panel.properties` above the group `ui:panel.sim_controls`, `ui:panel.performance`.

Primary panel: `ui:panel.viewport`. Performance is the Performance view of `ui:panel.performance` (step milliseconds); Diagnostics is `ui:panel.log`; physics parameters are `ui:panel.physics_params`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(physics_experimentation)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Bodies and document hierarchy | 40, 56, 280, 560 | 40, 56, 280, 560 | 64, 56, 200, 560 |
| Force fields and asset browser | 40, 621, 280, 435 | 40, 621, 280, 123 | rail: 40, 56, 24, 560 |
| DOC group | 325, 56, 1250, 755 | 325, 56, 696, 443 | 269, 56, 526, 435 |
| Viewport | 325, 80, 1250, 731 | 325, 80, 696, 419 | 269, 80, 526, 411 |
| Sim timeline and log | 325, 816, 1250, 240 | 325, 504, 696, 240 | 269, 496, 526, 120 |
| Physics parameters and properties | 1580, 56, 340, 480 | 1026, 56, 340, 480 | 800, 56, 200, 560 |
| Sim controls and performance | 1580, 541, 340, 515 | 1026, 541, 340, 203 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 280 − 340 = 1250`; DOC height `995 − 240 = 755`; left groups 560 and `995 − 560 = 435`; right groups 480 and `995 − 480 = 515`.
- 1366×768: no collapse step. Centre width `1316 − 620 = 696`; DOC height `683 − 240 = 443`; left groups 560 and `683 − 560 = 123`; right groups 480 and `683 − 480 = 203`. No clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `984 − 24 − 200 − 5 − 5 − 200 − 24 = 526`; DOC height `560 − 120 − 5 = 435`. Splitters: x 264 to 269, x 795 to 800, y 491 to 496. The viewport is 526 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** sandbox transport (Init, Play, Pause, Step, Stop, Reset: `sim.init`, `sim.play`, `sim.pause`, `sim.step`, `sim.stop`, `sim.reset`), Step count field (1 to 1000 steps for Step), Record and Stop record (`sim.record_start`, `sim.record_stop`), Replay (`sim.replay`), Bake (`sim.bake`), Wind toggle (opens the wind field editor), Show colliders, Show contacts, Show forces, Show energy.
- **Tool strip:** Select, Grab (drags a body through an anchor: `sim.drag_attachment` per boundary, released with `sim.drag_release`; the anchor is an `AnchorRef` of `physics/sandbox-control.md` section 2, never a sandbox index), Push (`sim.apply_impulse` on release), Move collider (`sim.move_collider`), Poke water (`sim.poke_water`, enabled only when a water field exists), Pan, Zoom.
- **Status bar:** step index, simulated time (`step_index / step_rate`, seconds), sandbox state, contact count, energy, recording state.

## 4. Task-specific tools

- **Physics parameters** (`ui:panel.physics_params`). Two groups with two owners:
  - *Sandbox configuration (session, `sim.set_config`):* step rate (30 to 1000, default 120) and substeps (1 to 16, default 4), ADR-0602. These are session values, not document values. A change rebuilds the sandbox at step 0 (state `Paused` at step 0) and discards any recording, because a recording is only valid for its configuration.
  - *Document values (`physics.*`):* the material table (friction, restitution, density) and the force defaults. Each change is one undoable entry.
- **Physics bodies** (`ui:panel.physics_bodies`): body kinds (particle chain, static, dynamic) and collider kinds (sphere, capsule, box, convex prism, disc, horizontal capsule, height-field) with their parameters.
- **Force fields** (`ui:panel.force_fields`): gravity, wind (base vector and gust octaves, ADR-0607), displacement fields for grass (ADR-0605), water (ADR-0606). Each field's parameter change is `sim.set_force_fields` (session).
- **Sim timeline** (`ui:panel.sim_timeline`): the step axis of the live run or the recording, with event markers and checkpoint markers (every 120 steps, ADR-0604).

## 5. Components

```
PhysicsExperimentationWorkspace
├─ ToolOptionsBar: Init, Play, Pause, Step, Stop, Reset, StepCount, Record, Replay, Bake, Wind, ShowToggles
├─ ToolStrip (grab, push, move collider, poke water)
├─ DockArea
│  ├─ PhysicsBodies / DocumentHierarchy
│  ├─ ForceFields / AssetBrowser
│  ├─ Viewport (sandbox scene, contacts, force arrows, energy colour)
│  ├─ SimTimeline (step axis, markers) / Log (solver residual, events)
│  ├─ PhysicsParameters / Properties
│  └─ SimControls (transport, recording info) / Perf (Performance view, step milliseconds)
└─ StatusBar
```

## 6. Interaction state diagram (main task: push a vegetation body and record)

Sandbox states are the physics session modes of `physics/sim-state.md` section 6.1: `Stopped` (no `SimSession`), `Paused` and `Running`. This document adds two flags and one job state to them: `Recording` (the recording flag, set while the session is `Paused`), `Stale` (a flag set on a `Paused` session by a description edit) and `Replaying` (a running `sim.replay` job). No other sandbox state name is used in this document.

| From | Trigger | To | Command |
|---|---|---|---|
| `Stopped` | Init | `Paused` at step 0 | `sim.init` (from the document's physics description) |
| `Paused` | Play | `Running` | `sim.play` |
| `Running` | Pause | `Paused` | `sim.pause` |
| `Running`, `Paused` | Stop | `Stopped`; a recording in progress is ended and kept as `Recorded` | `sim.stop` |
| `Paused`, `Stale` | Reset | `Paused` at step 0; a recording is discarded; `Stale` is cleared | `sim.reset` |
| `Paused` | Step | `Paused`, step index advanced | `sim.step` |
| `Paused` | Record | `Paused` with the recording flag (`Recording`) | `sim.record_start` |
| `Recording` | Stop record | `Paused` with the recording held as `Recorded` (derived, ADR-0608) | `sim.record_stop` |
| `Recording` | Stop | `Stopped`; the recording is kept as `Recorded` | `sim.stop` (ends the recording too) |
| `Recording` | Reset | `Paused` at step 0; the recording is discarded | `sim.reset` |
| `Recording` | Init | refused: Init is disabled while a session exists | none |
| `Paused` | Replay | `Replaying`, then `Paused` (verified) or `Paused` with `err:sim.replay_diverged` | `sim.replay` |
| `Paused` | description edit (`physics.body_set`) | `Stale`; one entry | `physics.body_set` |
| `Stopped` | description edit (`physics.body_set`) | no state change (no session exists; the next Init reads the edited description); one entry | `physics.body_set` |
| `Recording` | description edit (`physics.body_set`) | refused with `err:sim.recording_active` (`physics/errors.md`); the workspace disables the control and issues no command | none |
| `Replaying` | description edit (`physics.body_set`) | refused with `err:sim.job_active` (`physics/errors.md`); the workspace disables the control and issues no command | none |
| `Running` | description edit (`physics.body_set`) | refused with `err:sim.running` (`physics/errors.md`); the workspace disables the control and issues no command | none |
| `Stale` | Play | refused until Reset | none |

A `Stale` sandbox shows a banner and needs Reset (which re-initialises from the description) before it runs again. `Recorded` is a state of the recording, not of the sandbox: the sandbox is `Paused` while a recording is held.

Push: `Running` or `Paused` → (press on a body with Push) `Aiming` (preview arrow, no command) → (release) one `sim.apply_impulse` at the next step boundary (section 7.4) → `Running` or `Paused`.

## 7. Operations

### 7.1 Steps, time and the backlog
- Simulation time is `step_index / step_rate` seconds; the status bar shows it with three decimals. The sandbox never reads wall time (ADR-0602): Play requests step counts from host ticks, and the requests are recorded with the steps.
- Step N steps: `sim.step` with `N` in 1 to 1000. A request above 1000 is refused in the field.
- **Backlog policy (browser and native).** Steps owed by the Play clock are queued in order. No requested step is dropped. At most 8 steps run in one animation frame in the browser (REQ-UI-727); the rest wait for later frames. The step count after `T` seconds of play is `floor(T × step_rate)`, whatever the frame rate, once the backlog is drained.
- **Hosting.** The live sandbox state is `session` state (`contracts.md` §3). Each batch of steps is an `Effect::Job` of a pure kind that takes the sandbox state by value and returns the advanced state, which re-enters as `Command::EffectResult` (contracts §14). The native host runs batches on the jobs thread pool; the browser runs them on the page thread with the 8-step budget. Only the session owner (ARCH) holds the sandbox state.

### 7.2 Wind and fields
- Wind editor: base vector (three numbers in m/s), gust amplitude, gust frequency and octave count (ADR-0607). Commits on Enter or blur with `sim.set_force_fields`. Field changes take effect on the next step; the sandbox state is not reset.

### 7.3 Replay and bake
- Replay (`sim.replay`) re-runs a recording from its initial state; checkpoint mismatch shows `err:sim.replay_diverged` at the first differing checkpoint in the Log panel (ADR-0604).
- Bake (`sim.bake`) produces derived baked channels (ADR-0608). Writing them into a clip is an animation command performed from the animation workspace.

### 7.4 Per-frame and per-move requests on the step grid
Requests that a held key or a drag produces (`sim.apply_force`, `sim.drag_attachment`, `sim.move_collider`, and the Push impulse) are never sent per host frame or per pointer move. The workspace:

1. Samples the held key or the pointer once per step boundary of the sandbox, not per frame.
2. Sends one request per boundary, carrying the `at_step` payload field: the step index the sandbox executes next (the request applies before that step).
3. Records the request with its `at_step`, so a recording made at one frame rate replays identically at another.

A held key emits one `sim.apply_force` per step boundary while held. A drag emits one `sim.drag_attachment` or `sim.move_collider` per step boundary, with the latest pointer position. A Grab drag names its anchor by `AnchorRef` and a body by `BodyId`. When the Grab is released, one `sim.drag_release { anchor, at_step }` is sent for the next step boundary; `sim.release_forces` is not used for a body drag, because it removes forces and does not release an anchor (`physics/sandbox-control.md` section 4). A Push release emits one `sim.apply_impulse` with `at_step` equal to the next step index.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Init, Play, Pause, Stop, Reset | `sim.init`, `sim.play`, `sim.pause`, `sim.stop`, `sim.reset` | none (session) |
| Step button | `sim.step` | none (session) |
| Record / Stop record | `sim.record_start`, `sim.record_stop` | none (derived recording) |
| Replay | `sim.replay` | none (derived) |
| Bake | `sim.bake` | none (derived) |
| Push release | `sim.apply_impulse` (`at_step`) | none (session) |
| Force apply (hold) | `sim.apply_force` once per step boundary (`at_step`) | none (session) |
| Grab drag | `sim.drag_attachment` once per step boundary (`at_step`, `anchor: AnchorRef`) | none (session) |
| Grab release | `sim.drag_release` (`anchor`, `at_step`), once | none (session) |
| Move collider drag | `sim.move_collider` once per step boundary (`at_step`) | none (session) |
| Poke water | `sim.poke_water` | none (session) |
| Wind or field edit | `sim.set_force_fields` | none (session) |
| Sandbox config (step rate, substeps) | `sim.set_config` (rebuilds at step 0) | none (session) |
| Body / collider / constraint edit | `physics.body_set`, `physics.collider_set`, `physics.constraint_set` (and add or remove forms) | one entry each |
| Material or force default edit | `physics.material_set`, `physics.force_default_set` | one entry each |
| Driver edit | `sim.set_driver` | none (session) |
| Describe for export | `qry:physics.describe` | not applicable |

## 9. Focus and keyboard

- Space plays and pauses the sandbox; `.` steps one step; Shift+`.` steps ten; Escape stops the sandbox only when no drag is in progress.
- **Push** is a tool of the tool strip (section 3), and the Push tool is the only mode in which arrow keys push. With the Push tool active and a body selected, each arrow key press applies one impulse of 0.1 N·s (`sim.apply_impulse`, `at_step` on the step grid, section 7.4). The directions are in the world frame of contracts §7.2: Left is −X, Right is +X, Up is −Z (away from the viewer), Down is +Z (toward the viewer). Shift with an arrow key does not change the magnitude.
- Tab order: transport, step count, parameters, bodies list, force fields.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The force fields group of the left dock and the sim controls group of the right dock become 24-point rails at the window edges.
- `H` minimal (640 to 719): step 3. The sim timeline and log group is 120 high and its controls stay in the tool-options bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

- Native sandbox batches run on the jobs thread pool (section 7.1). Browser sandbox batches run on the page thread in bounded batches: one animation frame runs at most 8 steps of the default configuration (REQ-UI-727).
- Results are identical across hosts: same step rate, same substeps, same recording format (ADR-0602, ADR-0604).
- Browser workers run recordings' verification jobs (ADR-0908).

## 12. End-to-end walkthrough (vegetation test, steps 1 to 5)

1. The user activates the workspace (`cmd:workspace.activate`) and selects a generated shrub. The description is read by `qry:physics.describe`.
2. The user presses Init: `sim.init`; the sandbox is `Paused` at step 0.
3. The user sets a wind gust in the wind editor: `sim.set_force_fields`; presses Play: `sim.play`; the branches sway.
4. The user drags a capsule collider through the shrub with Move collider: one `sim.move_collider` per step boundary, with `at_step`; contacts appear; the energy field updates.
5. The user presses Record, runs 600 steps, presses Stop record: `sim.record_start`, `sim.step`, `sim.record_stop`; Replay verifies checkpoints (`sim.replay`).

## 13. Requirements and acceptance criteria

### REQ-UI-720 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-720.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("physics_experimentation")].
do := [open_workspace("ws.physics_experimentation")].
expect := [region_rect("bodies_and_document_hierarchy", 1920, 1080) == rect(40, 56, 280, 560), region_rect("bodies_and_document_hierarchy", 1366, 768) == rect(40, 56, 280, 560), region_rect("bodies_and_document_hierarchy", 1024, 640) == rect(64, 56, 200, 560), region_rect("force_fields_and_asset_browser", 1920, 1080) == rect(40, 621, 280, 435), region_rect("force_fields_and_asset_browser", 1366, 768) == rect(40, 621, 280, 123), region_rect("force_fields_and_asset_browser", 1024, 640) == rect(40, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(325, 56, 1250, 755), region_rect("doc_group", 1366, 768) == rect(325, 56, 696, 443), region_rect("doc_group", 1024, 640) == rect(269, 56, 526, 435), region_rect("viewport", 1920, 1080) == rect(325, 80, 1250, 731), region_rect("viewport", 1366, 768) == rect(325, 80, 696, 419), region_rect("viewport", 1024, 640) == rect(269, 80, 526, 411), region_rect("sim_timeline_and_log", 1920, 1080) == rect(325, 816, 1250, 240), region_rect("sim_timeline_and_log", 1366, 768) == rect(325, 504, 696, 240), region_rect("sim_timeline_and_log", 1024, 640) == rect(269, 496, 526, 120), region_rect("physics_parameters_and_properties", 1920, 1080) == rect(1580, 56, 340, 480), region_rect("physics_parameters_and_properties", 1366, 768) == rect(1026, 56, 340, 480), region_rect("physics_parameters_and_properties", 1024, 640) == rect(800, 56, 200, 560), region_rect("sim_controls_and_performance", 1920, 1080) == rect(1580, 541, 340, 515), region_rect("sim_controls_and_performance", 1366, 768) == rect(1026, 541, 340, 203), region_rect("sim_controls_and_performance", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-720.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/physics-experimentation.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("physics_experimentation", Size)].
golden := stored_golden_image(workspace("physics_experimentation"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.physics_experimentation", Size)].
```

### REQ-UI-721 — Sandbox commands never enter the history

- **Statement:** Every `sim.*` command issued by this workspace produces no history entry.
- **Priority:** must

#### AC-UI-721.1 — No history

- **Criterion:** After 300 sandbox commands (init, play, steps, pushes, drags, field edits, recording), the history head and the document canonical encoding are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.physics_experimentation"), sandbox_commands(300, ["init", "play", "steps", "pushes", "drags", "field_edits", "recording"])].
do := [run_sandbox_commands(300)].
expect := [history_head_after == history_head_before, canonical_encoding_after == canonical_encoding_before].
```

### REQ-UI-722 — Fixed-step time display

- **Statement:** Simulated time is displayed as `step_index / step_rate` seconds, never from wall time.
- **Priority:** must

#### AC-UI-722.1 — Display value

- **Criterion:** At step rate 120, step index 360 displays "3.000 s", and the value is independent of the frame rate in a 10-second scripted run at 30 and 144 Hz display.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.physics.time_text(360, 120) == "3.000 s")
    & all(Hz, ws.physics.display_rate,
        holds(array.all(ws.physics.scripted_run_frames(Hz), F => ws.physics.time_shown(F) == ws.physics.time_text(step_index(F), 120)))).
evidence := [concrete, exhaustive].
```

### REQ-UI-723 — Stale sandbox blocks running until reset

- **Statement:** After a description edit the sandbox is `Stale`; Play is refused until Reset; a running sandbox refuses description edits.
- **Priority:** must

#### AC-UI-723.1 — Stale and running rules

- **Criterion:** Editing a body in `Paused` marks the sandbox `Stale` and disables Play; editing in `Running` emits 0 commands and shows the running-sandbox error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.physics_experimentation"), sandbox_state(Paused()), sandbox_state(Running())].
do := [edit_body(Paused()), edit_body(Running())].
expect := [sandbox_state_after(Paused()) == Stale(), play_enabled_after(Paused()) == false, commands_emitted(Running()) == 0, shown_error(Running()) == Err("sim.running")].
```

#### AC-UI-723.2 — Settings rebuild

- **Criterion:** Changing the step rate from 120 to 240 while `Paused` at step 360 sets the step index to 0, sets the state to `Paused`, and discards a held recording; the document canonical encoding is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.physics_experimentation"), sandbox_state(Paused()), step_index(360), step_rate(120), recording_held(true)].
do := [set_step_rate(240)].
expect := [step_index == 0, sandbox_state == Paused(), recording_held == false, canonical_encoding_after == canonical_encoding_before].
```

### REQ-UI-724 — Step count bound

- **Statement:** The Step count field accepts integers 1 to 1000.
- **Priority:** must

#### AC-UI-724.1 — Bound

- **Criterion:** Entering 0 shows 1; entering 1001 shows 1000 and emits one `sim.step` with 1000 when Step is pressed.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.physics.step_field_after(0) == 1 and ws.physics.step_field_after(1001) == 1000 and ws.physics.step_press_commands(1001) == [cmd:sim.step(1000)]).
evidence := concrete.
```

### REQ-UI-725 — Push produces one impulse per release

- **Statement:** A push drag emits no command until release, then exactly one `sim.apply_impulse` with `at_step` on the step grid.
- **Priority:** must

#### AC-UI-725.1 — One impulse

- **Criterion:** A drag of 50 moves emits 0 commands before release and 1 on release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.physics_experimentation"), tool_selected("push"), body_selected()].
do := [drag_moves(50), release()].
expect := [commands_before_release == 0, commands_on_release == 1].
```

#### AC-UI-725.2 — Arrow directions

- **Criterion:** With the Push tool and a body selected, one press of each arrow key emits one `sim.apply_impulse` of magnitude 0.1 N·s with direction (−1, 0, 0), (1, 0, 0), (0, 0, −1) and (0, 0, 1) for Left, Right, Up and Down.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, arrow_key,
        holds(ws.physics.push_ready())
        => holds(ws.physics.push_press_count(K) == 1
              and ws.physics.push_press_command_id(K) == "sim.apply_impulse"
              and ws.physics.push_press_impulse(K) == impulse(0.1, (K == Left() -> v3(-1.0, 0.0, 0.0) ; K == Right() -> v3(1.0, 0.0, 0.0) ; K == Up() -> v3(0.0, 0.0, -1.0) ; v3(0.0, 0.0, 1.0))))).
evidence := exhaustive.
```

### REQ-UI-726 — Replay divergence is shown at the first checkpoint

- **Statement:** A replay that diverges reports `err:sim.replay_diverged` with the first differing checkpoint index.
- **Priority:** must

#### AC-UI-726.1 — Location

- **Criterion:** For a recording altered at step 1000, replay reports the checkpoint at step 1080 (the first checkpoint, a multiple of 120, after the altered step 1000) and the Log row names it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recording_altered_at(1000), checkpoint_every(120)].
do := [replay_recording()].
expect := [replay_error == Err("sim.replay_diverged"), first_divergent_checkpoint == 1080, log_row_checkpoint == 1080].
```

#### AC-UI-726.2 — Frame-rate independence

- **Criterion:** A recording with held-key and drag requests made at 30 Hz display replays with zero divergence at 144 Hz display, because each request carries the `at_step` of its boundary.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [recording(held_key_and_drag_requests, 30)].
do := [replay_recording(144)].
expect := [divergence_count == 0, array.all(recorded_requests, R => has_at_step(R))].
```

### REQ-UI-727 — Browser sandbox budget

- **Statement:** In the browser, one animation frame runs at most 8 sandbox steps of the default configuration, and owed steps are carried to later frames.
- **Priority:** must

#### AC-UI-727.1 — Budget

- **Criterion:** Playing for 60 frames at 60 Hz in the browser advances the step count by at most 480 and never more than 8 per frame; after the play clock has advanced 1 s with frames stalled, the steps run on the following frames reach `floor(1 s × 120) = 120` with none dropped.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-UI-PLAY-BROWSER".
unit := "sim_step".
threshold := at_most(480).
expect := [max_steps_per_frame =< 8, steps_after_stalled_second == 120, dropped_steps == 0].
```

### REQ-UI-728 — Keyboard reach

- **Statement:** Transport, stepping, push and parameter fields are reachable by keyboard.
- **Priority:** must

#### AC-UI-728.1 — Keyboard only

- **Criterion:** A keyboard-only script inits, plays, steps 10, pauses and records with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [keyboard_only(true), workspace("ws.physics_experimentation")].
do := [press("sim.init"), press("sim.play"), set_step_count(10), press("sim.step"), press("sim.pause"), press("sim.record_start")].
expect := [pointer_events == 0, commands_issued == [cmd:sim.init(), cmd:sim.play(), cmd:sim.step(10), cmd:sim.pause(), cmd:sim.record_start()]].
```

### REQ-UI-729 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-729.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.physics_experimentation")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

## 14. Errors

The running-sandbox error (`err:sim.running`), the replay divergence error (`err:sim.replay_diverged`) and the PHY owner's codes are shown inline in the Sim controls or Log panel (`_interfaces.md` §1). Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- The sandbox state and simulated time are announced on state change, not per step.
- Keyboard-only use is complete (REQ-UI-728).
- Reduced motion stops the force-arrow animation; arrows are drawn static.

## 16. Test identifiers

### TEST-UI-720 — Layout, step bounds, push and keyboard reach

- **Verifies:** AC-UI-720.1, AC-UI-724.1, AC-UI-725.1, AC-UI-725.2, AC-UI-728.1, AC-UI-729.1
- **Method:** ui-interaction

### TEST-UI-721 — Sandbox history, stale rules, settings rebuild and replay location

- **Verifies:** AC-UI-721.1, AC-UI-723.1, AC-UI-723.2, AC-UI-726.1, AC-UI-726.2
- **Method:** integration

### TEST-UI-722 — Fixed-step time display

- **Verifies:** AC-UI-722.1
- **Method:** unit

### TEST-UI-723 — Browser sandbox step budget

- **Verifies:** AC-UI-727.1
- **Method:** perf-regression

### TEST-UI-724 — Golden screenshots at three sizes

- **Verifies:** AC-UI-720.2
- **Method:** golden-image
