# Simulation timeline

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-844 to REQ-UI-845. Recordings, their events and their bakes are PHY's
(`qry:sim.recordings`, `qry:sim.recording_info`, `qry:sim.events`; `cmd:sim.load_recording`, `cmd:sim.replay`, `cmd:sim.bake`,
`cmd:sim.pin_baked`). A recording stores step counts, never times (rulings-r1 R2.5). The registry row
`ui:panel.sim_timeline` is in `application-shell/panel-registry.md` §1.

## Simulation timeline panel (`ui:panel.sim_timeline`)

Lists the stored recordings and bakes of the asset, shows each recording's steps and events along a step axis, and opens a
recording as the session, replays it to verify, bakes it to animation channels, or pins the bake in the project store.

### Layout (px)

```
+-- Simulation timeline ------------------------------ [load] [replay] --+ 24
| Recording      Steps     Events   Bake      Pinned                    | 20
| fall_01        0-1 440   3        baked     yes                       | 20
| push_02        0-600     1        none      no                        | 20
+----------------------------------------------------------------------------+
| step axis 0 ─────────────────── 1 440                                          | 24
|        ▲ impact 412   ▲ landing 980                                          | 20
| [bake] [pin]                                                           | 24
+----------------------------------------------------------------------------+
```

- The axis is in steps. Event markers show their step, never a time.

### Data source

- `qry:sim.recordings` for the list; `qry:sim.recording_info` for the focused recording's summary.
- `qry:sim.events` for the event markers of the focused recording over the visible step range.

### Controls

| Control | Command |
|---|---|
| Load (per row) | `cmd:sim.load_recording`, which enters the session from the stored recording |
| Replay | `cmd:sim.replay` (verifies by replay; sends no change to the recording) |
| Bake | `cmd:sim.bake` to channels |
| Pin | `cmd:sim.pin_baked` for a baked channel set |

### Selection

The focused recording is panel-local focus. The event marker focus is panel-local.

### States

| State | Text |
|---|---|
| No recordings | "No recordings. Record a run from the simulation controls." |
| Recording unreadable | "This recording cannot be read. Replay reports the cause." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Load; Replay; Bake; Pin (when baked); Copy recording id.

### Keyboard

Listbox model for recordings; Left and Right move the event marker focus one event; Enter loads the focused recording.

### Accessibility

Each recording row names its steps and event count; each marker names its kind and step.

### Native and browser

Identical.

### REQ-UI-844 — Steps and events, never times
- **Statement:** The axis and the event markers show step numbers from `qry:sim.recording_info` and `qry:sim.events`; the panel shows no time derived from a recording.
- **Priority:** must

#### AC-UI-844.1 — Step labels
- **Criterion:** For a recording of steps 0 to 1 440 with an event at step 412, the axis ends at 1 440 and the marker reads "impact, step 412", with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(axis_end(recording(0, 1440, events([event("impact", 412)]))) == 1440 and marker_text(event("impact", 412)) == "impact, step 412").
evidence := concrete.
```

### REQ-UI-845 — One command per action
- **Statement:** Load, Replay, Bake and Pin each send exactly one command; Bake on an already baked recording sends nothing.
- **Priority:** must

#### AC-UI-845.1 — Envelope counts
- **Criterion:** Each of the four actions sends one envelope of its command; Bake on fall_01, which is already baked, sends zero envelopes and shows "Already baked".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [recording("fall_01", baked()), recording("push_02", unbaked())].
do := [click("Load", push_02), click("Replay", push_02), click("Bake", push_02), click("Pin", fall_01), click("Bake", fall_01)].
expect := [load_envelopes == [cmd:sim.load_recording()], replay_envelopes == [cmd:sim.replay()], bake_envelopes == [cmd:sim.bake()], pin_envelopes == [cmd:sim.pin_baked()], already_baked_envelopes == 0, already_baked_text == "Already baked"].
```

### TEST-UI-844 — Step labels
- **Verifies:** AC-UI-844.1
- **Method:** unit

### TEST-UI-845 — Envelope counts
- **Verifies:** AC-UI-845.1
- **Method:** ui-interaction
