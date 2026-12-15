# State machine editing aids: graph layout and simulation

Owner: ANI. Subsystem index: [index.md](index.md). The machine, its states, parameters, transition selection and crossfades are [state-machine.md](state-machine.md); the commands are [anim-commands.md](anim-commands.md) (`animstate.*`). The existing
panel `ui:panel.animation_states` shows the machine as a list and a table; `ui:control.animation_states.graph_view` (frontend `anim-state-graph.md`) shows it as a node graph. A graph needs two things the machine does not have: positions for its nodes, and a way to run the machine on a script of
parameter changes without playing a clip. Both are added here and change no transition rule (ADR-1309).

## 1. Layout

```rust
pub struct AnimStateMachine {
    // ... fields of state-machine.md §1 ...
    pub layout: OrdMap<StateName, StatePosition>,     // presentation only; keys are states of the machine; at most MAX_STATES_PER_MACHINE
}
pub struct StatePosition { pub x: i32, pub y: i32 }  // graph units, -1,000,000 ..= 1,000,000
```

`layout` never influences evaluation: the evaluation function reads no field of it (INV-ANI-020), and two machines that differ only in `layout` evaluate identically. It is stored (it is the artist's arrangement and must survive reload and undo) and is part of the machine's content hash. A state without
an entry is placed by the interface's automatic layout, which is a view computation and stores nothing. `cmd:animstate.remove_state` removes the state's entry; `cmd:animstate.add_state` creates none.

### cmd:animstate.set_layout — Place states on the graph

- **Satisfies:** REQ-ANI-146
- **Payload:** `AnimstateCommand::SetLayout` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, positions: Vec<(StateName, StatePosition)> }`, 1 ..= 256 entries.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, `err:animstate.not_found`, `err:animstate.state_not_found`, `err:animstate.layout_invalid` (`reason`: `out_of_range`, `duplicate`).
- **Undo:** One step restores the previous positions of the named states.
- **Surfaces:** MCP `animstate_set_layout`; CLI `eidovra animstate layout`; UI `ui:control.animation_states.graph_view` (drag of nodes, "Auto layout" button).

A drag of several selected nodes sends one command on release.

## 2. Simulation

### type:StateScript

- **Owner:** ANI

```rust
pub struct StateScript {
    pub steps: Vec<ScriptStep>,         // ascending time; 1 ..= MAX_SCRIPT_STEPS (1,024)
    pub duration: TimeUs,               // simulated span, 1 ..= MAX_SIM_US (60,000,000)
    pub tick: TimeUs,                   // simulated tick length, 1,000 ..= 1,000,000 µs (default 16,000)
}
pub struct ScriptStep { pub at: TimeUs, pub param: StateParamName, pub value: StateParamValue }   // Trigger value true fires the trigger
```

### qry:animstate.simulate — Run a machine on a script

- **Satisfies:** REQ-ANI-147
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, script: StateScript }`.
- **Result:** `Vec<TraceEntry>` with `TraceEntry { at: TimeUs, current: StateName, state_time: TimeUs, fade: Option<(StateName, TimeUs, TimeUs)>, event: Option<TraceEvent> }`, `TraceEvent { Entered { from: StateName, transition: TransitionKey }, FadeDone, Trigger { param: StateParamName, consumed: bool } }`. One entry for the start (`at` 0) and one for every tick at which the current state, a fade or a trigger changed; at most 4,096 entries (a longer trace is cut at the last entry with `truncated` true in `TraceSummary`).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, `err:animstate.not_found`, `err:animstate.script_invalid` (`step`, `reason`: `unknown_param`, `kind_mismatch`, `unordered`, `time_out_of_range`), `err:anim.query_limit_exceeded`.

The simulation starts from `MachineRuntime::initial(machine)` (state-machine.md §1) and, at each simulated tick `k × tick`, first applies every script step with `at` at or before the tick time that has not been applied (in script order), then performs the machine step of state-machine.md §4 for `tick` microseconds with the clip durations read from the document.
It uses the same pure `step` function as playback, writes no session state (the real runtime and playhead are untouched), and reads no clock. Because it is that function, the trace is exactly what playback would do for the same parameter changes at the same ticks (AC-ANI-147.1).

## 3. Requirements

### REQ-ANI-146 — Layout is presentation that never affects evaluation

- **Statement:** State positions are stored on the machine, are validated against the machine's states, round-trip through serialization and undo, and no evaluation reads them.
- **Priority:** should

#### AC-ANI-146.1 — No effect on evaluation

- **Criterion:** For 500 generated machines, replacing the `layout` by any other valid layout leaves `qry:anim.evaluate` at 100 random times and every `qry:animstate.simulate` trace equal (zero differences); `cmd:animstate.set_layout` with a state not in the machine is refused with `err:animstate.state_not_found` and changes nothing; removing a state removes its entry.
- **Verification:** property
- **Class:** exact

### REQ-ANI-147 — Simulation equals playback

- **Statement:** `qry:animstate.simulate` runs the same pure machine step as playback on a script of parameter changes, changes no session or document state, and yields the same sequence of states, fades and trigger consumptions that playback with those changes at those ticks would.
- **Priority:** must

#### AC-ANI-147.1 — Equal to playback

- **Criterion:** For 500 generated machines and scripts, the state, state time and fade at every simulated tick equal those of a playback runtime that is ticked by the same `tick` and receives the same `animstate.set_param` commands at the same ticks, with zero differences; the document revision and the session runtime are unchanged by the query.
- **Verification:** property
- **Class:** exact

#### AC-ANI-147.2 — Worked trace

- **Criterion:** A machine with states Idle (entry, clip 1 s, Loop) and Walk, one transition Idle to Walk with condition `speed > 0.1`, `AtEnd` exit and crossfade 200,000 µs, and the script `speed = 0.5` at 300,000 µs with tick 100,000 µs over 2,000,000 µs, yields: the start entry in Idle at 0; no transition at 300,000 µs (the exit rule `AtEnd` waits for the state's end); an `Entered { Idle to Walk }` entry at 1,000,000 µs with `fade` of duration 200,000 µs; and a `FadeDone` entry at 1,200,000 µs.
- **Verification:** unit
- **Class:** exact

### INV-ANI-020 — Layout is not read by evaluation

- **Statement:** The animation evaluation, the machine step and the simulation are functions that do not depend on any `AnimStateMachine.layout` value.
- **Verification:** static-analysis

### TEST-ANI-146 — Layout
- **Verifies:** AC-ANI-146.1, INV-ANI-020
- **Method:** property

### TEST-ANI-147 — Simulation
- **Verifies:** AC-ANI-147.1, AC-ANI-147.2
- **Method:** property

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:animstate.layout_invalid` | A layout position is out of range or a state is named twice. | `reason` | REQ-ANI-146 |
| `err:animstate.script_invalid` | A script step names an unknown parameter, has the wrong kind, is out of order or out of range. | `step`, `reason` | REQ-ANI-147 |
