# Simulation jobs: the lifecycle of a running step, replay or bake

Owner: PHY. Decisions: ADR-0612 (one job slot per session; inputs captured at start; atomic replacement on completion).
Requirements: REQ-PHY-045 (`requirements-extensions.md`). Contract basis: `architecture/contracts.md` §5 (effects), §14 (jobs).
Resolves the lifecycle that `commands.md` §3 (`sim.step`, `sim.replay`, `sim.bake`) requires.

## 1. Which operations are jobs

| Operation | Runs as a job when | Job kind (`JobKind::SimRun` variant) |
|---|---|---|
| `sim.step { count }` | `count > INLINE_STEP_LIMIT` (5), or the simulation has more than `INLINE_PARTICLE_LIMIT` particles or `INLINE_CONSTRAINT_LIMIT` constraints (`performance.md` §2) | `Step` |
| `sim.replay` | always | `Replay` |
| `sim.bake` | always | `Bake` |

A session has at most one running job, held in `SimSession::job` (`commands.md` §1.3). A second job request, or a sandbox command
that changes the session while a job runs, returns `err:sim.job_active` (`errors.md` §2.2).

## 2. Types

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct SimJob {
    pub job: JobId,                        // ARCH `JobId`, unique per session
    pub kind: SimJobKind,
    pub start_hash: ContentHash,           // state_hash of the committed SimState at start (determinism.md §4)
    pub steps: u64,                        // steps requested; 0 for replay and bake
    pub captured_inputs: Vec<SimInput>,    // the session's pending inputs, moved into the job at start
    pub recording: Option<RecordingBuilder>, // the in-progress recording, moved into the job at start
    pub accounts_ticks: bool,              // session state only, not in the 0x08 encoding and not hashed: true when a tick started the job (ADR-1164 item 2)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SimJobKind { Step, Replay, Bake }

#[derive(Clone, Debug, PartialEq)]
pub struct StepOutput { pub state: SimState, pub events: Vec<TimedEvent>, pub recording: Option<RecordingBuilder> }

/// The in-progress recording: the fields of `SimRecording` (`recording-modes.md` §2) except `format_version` and `hash`, in this
/// declaration order. `end_step` is the step reached so far (`initial.step` at start, advanced by each step; final at `sim.record_stop`).
#[derive(Clone, Debug, PartialEq)]
pub struct RecordingBuilder {
    pub scope: SimScope,
    pub run: u64,
    pub bodies: Vec<BodyEntry>,
    pub config: SimConfig,
    pub initial: SimState,
    pub initial_hash: ContentHash,
    pub inputs: Vec<TimedInput>,
    pub checkpoints: Vec<Checkpoint>,
    pub events: Vec<TimedEvent>,
    pub frames: Option<PositionFrames>,
    pub end_step: u64,
}
```

The canonical encodings of these types are `encoding.md` §2 rows `0x08` to `0x0D`.

- The job input is `SimState` (by content hash, held in `derived`), the captured inputs and the recording builder, all by value.
  The job function is pure (contracts §14) and returns:
  - `Step`: `StepOutput { state: SimState, events: Vec<TimedEvent>, recording: Option<RecordingBuilder> }`;
  - `Replay`: `ReplayResult` (`recording-modes.md` §2.2);
  - `Bake`: `BakedChannels` (`recording-modes.md` §4.2).

## 3. Start

1. The command validates its arguments and, for `Step`, the pending inputs in list order (`sim-state.md` §5). A failing input is
   returned at once with `err:sim.input_invalid`, and no job starts.
2. The session is not changed by the start except for the job slot: `SimSession::job = Some(SimJob { .. })`,
   `captured_inputs` is the old `pending` (moved), `pending` becomes empty, and the recording builder is moved into the job.
   `SimSession::state` is unchanged.
3. The transition returns `Effect::Job(JobRequest)` for the kind (contracts §14). The receipt is `SimReceipt::JobStarted { job }`.

## 4. While a job runs

- Queries answer from the committed session state: the state before the job started, with `pending_inputs = 0` in
  `qry:sim.state`, and the recording flag as it was at start.
- Refused with `err:sim.job_active`, leaving the session unchanged: `sim.init`, `sim.stop`, `sim.play`, `sim.pause`, `sim.step`,
  `sim.reset`, `sim.set_config`, `sim.apply_force`, `sim.apply_impulse`, `sim.move_collider`, `sim.drag_attachment`,
  `sim.set_driver`, `sim.set_force_fields`, `sim.poke_water`, `sim.release_forces`, `sim.record_start`, `sim.record_stop`,
  `sim.load_recording`, `sim.replay` and `sim.bake`.
- A `Tick` received while a `SimRun` job is active is not dropped: the core keeps `tick_accounted` (`sandbox-control.md` §1) unchanged and
  computes the owed steps again from the next tick after the job completes. The core, not the app adapter, converts the tick time into
  the step count (ADR-0616); no clock is read by the job.
- Progress cadence (ruling R2.10): a `SimRun` job records progress every 16 job steps, and progress is excluded from the state hash
  (`determinism.md` §4). Progress reports carry the completed step index and never change the result.
- Cancellation is `Effect::CancelJob(job)` (ARCH). The job result of a cancelled job is ignored (§5).

## 5. Completion, cancellation and failure

| Event | Session after the event | Result delivered |
|---|---|---|
| `Command::EffectResult` with `Step` output for `job` | `state = output.state`; `event_log` gets `output.events` in order; `recording = output.recording`; `job = None`; `pending` stays empty | `SimReceipt::Stepped { step, events, triggers }` |
| `EffectResult` with `Step` output, `accounts_ticks` true | as the row above, and `tick_accounted` advances by `steps * 1_000_000` (`sandbox-control.md` section 1; ADR-1164 item 2) | the `SimReceipt::Stepped` of the job |
| `EffectResult` with `Replay` output | unchanged; the replay is stored in `derived` under the recording hash | the `ReplayResult` |
| `EffectResult` with `Bake` output | unchanged; the bake is stored in `derived` under (recording hash, selection hash) | the `BakedChannels` |
| `EffectResult` failure (`PhysError`) | unchanged state; `pending = captured_inputs`; recording restored; `job = None` | the failure, as the code of the failing step (`err:sim.step_failed` with `details.step`) for `Step` |
| `Effect::CancelJob(job)` | as before the start: `pending = captured_inputs`; recording restored; `job = None` | none; the job's later result is ignored |
| `EffectResult` for a job id that is not `SimSession::job` | unchanged | ignored |

- A job whose runner fails without a `PhysError` is reported as a failure with `err:sim.step_failed`.
- The output of a `Step` job satisfies `output.state.step = start.step + steps`; a violation is a failure with `err:sim.step_failed`.
- `sim.stop` and `sim.reset` are refused while a job runs; the job is cancelled first.

**The ending of a job as definitions (WG-6789).** The rows of the table above that end a job without a completion (`EffectResult` failure, `Effect::CancelJob`) have the same session after the event: `sim.job_ended_session` is the session with `pending` the `captured_inputs` of its job, `recording` the recording builder of its job, `job = None`, and every other field unchanged (the state, the event log and the bodies are not touched, so the state hash and the event log are those before the event). `sim.job_ended_state(State, Actor)` is the state with the session of the actor replaced by it. The result delivered by a failure is `sim.job_failed_result(Step)`, `err:sim.step_failed` whose `details.step` is `Step`, the step that failed (`errors.md` section 2.2); a cancellation delivers none.

```noema sim.job_end
def sim.job_ended_session :: sim_session -> sim_session.
sim.job_ended_session(Sess) :=
    case(job(Sess),
         [ Some(J) => SimSession(scope(Sess), mode(Sess), state(Sess), bodies(Sess), constraint_keys(Sess),
                                 captured_inputs(J), recording(J), event_log(Sess), None()),
           None() => Sess ]).

def sim.job_ended_state :: app_state -> actor_id -> app_state.
sim.job_ended_state(State, Actor) :=
    sim.with_session_of(State, Actor, sim.job_ended_session(map.get(sim(session(State)), Actor))).

def sim.job_failed_result :: u64 -> result(app_state, str).
sim.job_failed_result(Step) := Err("sim.step_failed").
```

## 6. Determinism

A job runs the same functions as the inline path (`determinism.md` §1; `performance.md` §2). For a given start state and
inputs, the output of a `Step` job equals the state and events of the same steps run inline in commands of at most
`INLINE_STEP_LIMIT` steps (REQ-PHY-045, AC-PHY-045.4).

## 7. Errors

`err:sim.job_active` (`errors.md` §2.2; `PhysError::JobActive { job }`). Step failures use the codes of `sim-state.md` §10
(`err:sim.step_failed`, `err:sim.nonfinite_state`, `err:sim.limit_exceeded`, `err:sim.input_invalid`).

## 8. Edge cases

- A `Step` job with `count = 0` is not a job; the command returns `SimReceipt::Stepped { step, events: 0, triggers: [] }` at once.
- A replay of a recording that is still being recorded is `err:sim.recording_inactive`, because only stored recordings replay.
- A job started with a recording active keeps recording in the job; `sim.record_stop` is refused until the job completes.

## References

Jobs and effects: `architecture/contracts.md` §5 and §14. Decision: ADR-0612.
