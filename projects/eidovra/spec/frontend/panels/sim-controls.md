# Simulation controls

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-842 to REQ-UI-843. The sandbox, its ticks and its recordings are
PHY's (`cmd:sim.init`, `cmd:sim.play`, `cmd:sim.pause`, `cmd:sim.step`, `cmd:sim.stop`, `cmd:sim.reset`, `cmd:sim.set_config`,
`cmd:sim.record_start`, `cmd:sim.record_stop`; `qry:sim.state`, `qry:sim.diagnostics`). Ticks come from the application clock
(ARCH `cmd:app.tick`); the play state is session playback state (rulings-r1 R2.5). The registry row
`ui:panel.sim_controls` is in `application-shell/panel-registry.md` §1.

## Simulation controls panel (`ui:panel.sim_controls`)

The transport and configuration of the live physics sandbox: start, play, pause, step, stop, reset, the time base and solver
settings, and recording. The panel shows the simulation's step count and its diagnostics next to the controls.

### Layout (px)

```
+-- Simulation ---------------------------------------------------------+ 24
| [init] [play] [pause] [step] [stop] [reset]     step 1 204  t 20.4 s  | 28
| Time base [ 1/120 s v ]  Solver [ 8 iterations v ]   [record] [stop rec] | 28
+---------------------------------------------------------------------------+
| Bodies 14 · contacts 9 · energy 12.5 J · stable                          | 20
+---------------------------------------------------------------------------+
```

- The step count is the simulation's count of steps; it is shown as an integer, and the time is derived from it for display.

### Data source

- `qry:sim.state` for the state (not built, built, playing, paused) and the step count. A stopped simulation (after `cmd:sim.stop`) is the state built that is neither playing nor paused.
- `qry:sim.diagnostics` for the counters in the footer.

### Controls

| Control | Command | Enable rule |
|---|---|---|
| Init | `cmd:sim.init` for the focused asset or scene | not built, or after stop |
| Play | `cmd:sim.play` | built and not playing |
| Pause | `cmd:sim.pause` | playing |
| Step | `cmd:sim.step` with one step | built and paused |
| Stop | `cmd:sim.stop` | built |
| Reset | `cmd:sim.reset` | built; rebuilds at step 0 |
| Time base, solver | `cmd:sim.set_config` with the whole config | built and paused |
| Record | `cmd:sim.record_start`; Stop recording: `cmd:sim.record_stop` | built |

### Selection

None. The panel writes no selection.

### States

| State | Text |
|---|---|
| Not built | "The simulation is not built. Use Init." |
| Playing | The Play control shows as active; Step is disabled with the reason "Pause to step" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

None beyond the controls, which are keyboard reachable.

### Keyboard

Space toggles Play and Pause through the shell's shortcut; the step key sends one `cmd:sim.step`.

### Accessibility

The transport buttons are named "Play simulation" and "Pause simulation"; the step count is a live region read
at most once per second.

### Native and browser

Identical.

### REQ-UI-842 — Enable rules
- **Statement:** Each transport control is enabled only in the state its row of the table names; a disabled control sends nothing and names its reason.
- **Priority:** must

#### AC-UI-842.1 — Enable matrix
- **Criterion:** Over the four states (not built, built and paused, playing, stopped), the enabled set of controls matches the table exactly, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.sim_controls"), sim_states([NotBuilt(), BuiltPaused(), Playing(), Stopped()])].
do := [set_state(State)].
expect := [enabled_set(NotBuilt()) == ["Init"], enabled_set(BuiltPaused()) == ["Play", "Step", "Stop", "Reset", "TimeBaseSolver", "Record"], enabled_set(Playing()) == ["Pause", "Stop", "Reset", "Record"], enabled_set(Stopped()) == ["Init", "Play", "Stop", "Reset", "Record"], differences == 0].
```

### REQ-UI-843 — One command per activation
- **Statement:** Each activation of a transport control sends exactly one command; Step sends one `cmd:sim.step` with one step.
- **Priority:** must

#### AC-UI-843.1 — Step envelope
- **Criterion:** Ten presses of Step while paused send ten `cmd:sim.step` envelopes, each with one step, and the step count rises by ten, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sim_paused()].
do := [press_step(10)].
expect := [envelopes_sent == 10, each_envelope == cmd:sim.step(steps(1)), step_count_after == step_count_before + 10, differences == 0].
```

### TEST-UI-842 — Enable matrix
- **Verifies:** AC-UI-842.1
- **Method:** ui-interaction

### TEST-UI-843 — Step envelopes
- **Verifies:** AC-UI-843.1
- **Method:** integration
