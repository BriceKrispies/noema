# Commands: physics.* and sim.*

Owner: PHY (namespaces `physics`, `sim`, `contracts.md` §9.1). Requirements: REQ-PHY-033, REQ-PHY-034, REQ-PHY-042.

Every command is one variant of `Command` (ARCH `architecture/commands.md` §1.1) through the mechanical mapping:
`cmd:physics.body_set` is `Command::Physics(PhysicsCommand::BodySet(..))`, `cmd:sim.apply_force` is
`Command::Sim(SimCommand::ApplyForce(..))`. MCP tools are generated from the registry (ADR-0010) with the names
`physics_body_set`, `sim_apply_force` (one tool per command); CLI forms are `eidovra physics body set`, `eidovra sim apply-force`.

Two classes:

- **Authored commands** (`physics.*`) change `project` state through the transition. They are undoable through revisions (§1.2).
- **Sandbox commands** (`sim.*`) change `session` state (a live `SimState`, a pending input queue, the recording flag) or create
  derived data. Session state is not undoable (contracts §3). Derived data is never undone. One sandbox command writes project state:
  `cmd:sim.pin_baked` records one non-undoable (`undoable = false`) `Registry` revision on the `project` branch when it adds a pin, and may return
  `err:project.pin_limit` (PER); it records no revision for a pin the table already holds (ADR-0875, `persistence/object-model.md` §3.2, `recording-modes.md` §4.5).
  Every other `sim.*` command records no revision.

Every command takes the envelope of `CommandEnvelope` (contracts §4). Every command that targets an asset carries the
`project`, `document` and `asset` fields as in DATA's commands (`data-model/commands-node.md`).

## 1. Types

### 1.1 Command enums

### type:PhysicsCommand — Variants of the `physics` namespace

- **Owner:** PHY

```rust
pub enum PhysicsCommand {
    BodySet(BodySetArgs),
    BodyRemove(BodyRemoveArgs),
    ColliderAdd(ColliderAddArgs),
    ColliderSet(ColliderSetArgs),
    ColliderRemove(ColliderRemoveArgs),
    ConstraintAdd(ConstraintAddArgs),
    ConstraintSet(ConstraintSetArgs),
    ConstraintRemove(ConstraintRemoveArgs),
    MaterialSet(MaterialSetArgs),
    ForceDefaultSet(ForceDefaultSetArgs),
}
```

### type:SimCommand — Variants of the `sim` namespace

- **Owner:** PHY

```rust
pub enum SimCommand {
    Init(SimInitArgs),
    Stop(SimScopeArgs),
    Play(SimPlayArgs),
    Pause(SimScopeArgs),
    Step(SimStepArgs),
    Reset(SimScopeArgs),
    SetConfig(SimSetConfigArgs),
    ApplyForce(ApplyForceArgs),
    ApplyImpulse(ApplyImpulseArgs),
    MoveCollider(MoveColliderArgs),
    DragAttachment(DragAttachmentArgs),
    DragRelease(DragReleaseArgs),
    SetDriver(SetDriverArgs),
    SetForceFields(SetForceFieldsArgs),
    PokeWater(PokeWaterArgs),
    ReleaseForces(SimScopeArgs),
    RecordStart(RecordStartArgs),
    RecordStop(SimScopeArgs),
    Replay(ReplayArgs),
    Bake(BakeArgs),
    LoadRecording(LoadRecordingArgs),
    PinBaked(PinBakedArgs),
}
```

### 1.2 Undo and the authored boundary

- Each successful `physics.*` command produces one revision (PER), recorded by the history entry that the transition appends for its changed document (ADR-1171, decision D1). Undo restores the parent revision's components of the affected
  node, bone or asset; the id counters are not restored (`data-model/commands-node.md` rule for allocation).
- A `sim.*` command with `Undo: none` is not in history. Its effect on the session is discarded by `sim.stop`.

### 1.3 Session

### type:SimSession — The sandbox state of one session

- **Owner:** PHY

```rust
/// Stored in `SessionState.sim: OrdMap<ActorId, SimSession>` (ADR-0148 item 4), one entry per actor. Not persisted; `derived` holds the recordings and bakes it creates.
#[derive(Clone, Debug, PartialEq)]
pub struct SimSession {
    pub scope: SimScope,                         // the asset or scene the simulation was built from
    pub mode: SimRunMode,                        // Stopped is represented by the absence of a SimSession
    pub state: SimState,
    pub bodies: BodyTable,                       // per-body and per-collider settings derived from the build (ADR-1165; not hashed, not recorded)
    pub constraint_keys: ConstraintKeyTable,     // the projection-order key of each constraint, derived from the build (ADR-1167 decision 9; not hashed, not recorded)
    pub pending: Vec<SimInput>,                  // inputs queued by sim.apply_* and sim.set_* commands; applied at the next step
    pub recording: Option<RecordingBuilder>,     // present while recording (recording-modes.md §2.1)
    pub event_log: Vec<TimedEvent>,              // events of the session since the last sim.init or sim.reset, ascending by step
    pub job: Option<SimJob>,                     // the running simulation job, if any (sim-jobs.md)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SimScope { Asset(Id<Asset>), Scene(Id<Scene>) }   // Scene: ENV

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SimRunMode { Paused, Running }

/// The body table of a session (ADR-1165). Derived from the build input by `sim.init` and `sim.reset`; session state only: it is not part
/// of `SimState`, not in its canonical encoding or hash, and not recorded (a replay rebuilds it from the current scene).
#[derive(Clone, Debug, PartialEq)]
pub struct BodyTable {
    pub bodies: Vec<BodyParams>,                 // one entry per body, in body index order (below)
    pub collider_objects: Vec<Option<Id<SceneObject>>>, // one entry per collider index of SimState.colliders (`collider.object`)
}

/// The settings of one body, read by the solver and the step commands (`physics/solver.md` sections 1 and 2).
#[derive(Clone, Debug, PartialEq)]
pub struct BodyParams {
    pub body: BodyRef,                           // the body of SimState this entry describes (rigids or particles, as `BodyEntry`, recording-modes.md section 2.4)
    pub motion: MotionType,                      // bodies.md section 1, `PhysicsBody::motion`
    pub gravity_scale: f64,                      // bodies.md section 1, `PhysicsBody::gravity_scale`
    pub linear_damping: f64,                     // bodies.md section 1, `PhysicsBody::linear_damping`
    pub angular_damping: f64,                    // bodies.md section 1, `PhysicsBody::angular_damping`
    pub drag_area: f64,                          // bodies.md section 1, `PhysicsBody::drag_area`
    pub driven: bool,                            // a Driven root's particle (bodies.md section 2, RootSpec::Driven, and section 3.4)
    pub pinned: bool,                            // a Pinned root's particle (bodies.md section 2, RootSpec::Pinned, and section 3.1: inv_mass 0)
    pub mass: Option<f64>,                       // kg: the authored mass of a rigid body, bodies.md section 4.2 rule 1 (not 1.0 / inv_mass); None for a particle, which has no mass (ADR-1166)
}

/// The projection-order key table of a session (ADR-1167 decision 9), beside the body table. One entry per element of `SimState.constraints`, in that order.
/// Derived by `sim.init` and `sim.reset` in the pass that builds the constraints (`sim-state.md` section 4.2); session state only: not part of `SimState`,
/// not in its encoding or hash, and not recorded.
#[derive(Clone, Debug, PartialEq)]
pub struct ConstraintKeyTable {
    pub keys: Vec<ConstraintIdKey>,
}

/// The `id_key` of `solver.md` section 3. The origin is the variant: `Authored` is origin 0, `Generated` origin 1.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConstraintIdKey {
    Authored(Id<Constraint>),   // the authored `Id` (its raw value orders ascending)
    Generated(u32, u32),        // (build-order index of the owning body or chain, index within it)
}
```

- **Body table (ADR-1165).** The table of the session is `SimSession::bodies`. Its body index `I` is the position of an entry in `BodyTable::bodies`; the entries are in build order (`sim-state.md` section 4.2 step 2, the order that `BodyEntry` of `recording-modes.md` section 2.4 uses), and the entry of a `BodyRef` is found by `body.index`. The collider index of `collider.object` is the index of `SimState::colliders`.
- **The constraint key table (ADR-1167 decision 9).** `SimSession::constraint_keys` is derived by `sim.init` and `sim.reset` in the pass that builds `SimState::constraints` (`sim-state.md` section 4.2), from the same build input: the entry at index `k` is `Authored(id)` for a constraint built from the authored `Constraint` `id`, and `Generated(owner, index)` for a constraint the build generates (the pinned-root and mesh-pin `Anchor`s of `solver.md` section 3, the chain `Distance` and `Bending` constraints and the mesh `Distance` and `Dihedral` constraints), with `owner` the build-order index of the owning body or chain and `index` the position within it. The table has exactly as many entries as `SimState::constraints`; it is read by `solver.constraint_sequence` and by nothing else, is not part of `SimState`, not hashed and not recorded (a replay rebuilds it from the current scene), as the body table.
- **How `sim.init` and `sim.reset` derive the table.** The table is built in the same pass as the state, from the same build input (`sim-state.md` section 4.1 for an asset, section 4.4 for a scene), so the two agree by construction. (1) For each `NodePhysics` with `body = Some(b)`, in node order, every body that its kind expands to (`bodies.md` section 3 table, section 4.2 step 2 of `sim-state.md`) gets one `BodyParams` entry with `motion`, `gravity_scale`, `linear_damping`, `angular_damping` and `drag_area` copied from `b` (`bodies.md` section 1, `PhysicsBody`); the `drag_area` of `b` is the stored value, already computed by `physics.body_set`. (2) `mass` is the rigid body's mass of `bodies.md` section 4.2 rule 1: `Explicit` gives the kilograms, `FromDensity` gives `density · Σ V_c` over the colliders of the node (volumes of `bodies.md` section 4.1). A particle has no mass: its `mass` is `None` and the force bound of a particle is the acceleration form of ADR-1166 (ledger WG-6756, question 2). `driven` and `pinned` are set for the particle of a `RootSpec::Driven` or `RootSpec::Pinned` root (`bodies.md` section 2) and false otherwise; a rigid body is neither (ledger WG-6756, question 1). (3) `collider_objects` is built as `sim-state.md` section 4.4 item 4 states: `Some(instance)` for a collider of an instance of a scene build, and `None` for every other collider (scene colliders and asset builds). The scene builds' entries follow the instance order of `commands.md` `cmd:sim.init`.

```noema sim.body_table
def body.motion :: body_table -> int -> motion_type.
body.motion(Table, I) := motion(array.at(bodies(Table), I)).

def body.gravity_scale :: body_table -> int -> f64.
body.gravity_scale(Table, I) := gravity_scale(array.at(bodies(Table), I)).

def body.linear_damping :: body_table -> int -> f64.
body.linear_damping(Table, I) := linear_damping(array.at(bodies(Table), I)).

def body.angular_damping :: body_table -> int -> f64.
body.angular_damping(Table, I) := angular_damping(array.at(bodies(Table), I)).

def body.drag_area :: body_table -> int -> f64.
body.drag_area(Table, I) := drag_area(array.at(bodies(Table), I)).

def body.mass :: body_table -> int -> option(f64).
body.mass(Table, I) := mass(array.at(bodies(Table), I)).

def body.driven :: body_table -> int -> bool.
body.driven(Table, I) := driven(array.at(bodies(Table), I)).

def body.pinned :: body_table -> int -> bool.
body.pinned(Table, I) := pinned(array.at(bodies(Table), I)).


def collider.object :: body_table -> int -> option(id(scene_object)).
collider.object(Table, C) := array.at(collider_objects(Table), C).

def body.at_ref :: body_table -> body_ref -> int -> bool.
body.at_ref(Table, R, I) := body(array.at(bodies(Table), I)) == R.

def body.index :: body_table -> body_ref -> int.
body.index(Table, R) := array.at(array.filter(body.at_ref(Table, R), array.tabulate(array.len(bodies(Table)), I, I)), 0).

def sim.body_mass :: body_table -> body_ref -> f64.
sim.body_mass(Table, B) := case(body.mass(Table, body.index(Table, B)), [ Some(M) => M, None() => 0.0 ]).

def sim.collider_kinematic :: sim_state -> body_table -> u32 -> bool.
sim.collider_kinematic(S, Table, C) :=
    case(sim.collider_body(S, C), [ Some(B) => motion(array.at(bodies(Table), body.index(Table, Rigid(B)))) == Kinematic(), None() => false ]).

def sim.collider_object :: sim_session -> u32 -> option(id(scene_object)).
sim.collider_object(S, C) := collider.object(bodies(S), C).
```

(`sim.body_mass` is read for a rigid body only; a particle has no mass, ADR-1166.)

- **Index types.** `body.index` is the entry of a `BodyRef` (the `BodyRef` of `BodyParams::body`), and `sim.collider_kinematic` reads the rigid owner of the collider (`sim.collider_body`, a rigid index) through it. A collider follows a `Particle` or is `Fixed` and then has no owner body that is `Kinematic` (`sim-state.md` section 2, `ColliderFollow`), so it is not kinematic.

- **Storage and key.** The field is `SessionState.sim`, an `OrdMap<ActorId, SimSession>` owned by PHY (ADR-0148 item 4). The key is the `ActorId`
  of the command's envelope: each actor has at most one sandbox, and an actor never reads or changes another actor's entry. A session-scoped
  `sim.*` command or `qry:sim.*` query of an actor without an entry returns `err:sim.not_initialised`.
- **Wake contribution `sim` (ADR-0149 item 1).** PHY registers the `WakeSource` named `sim` in `WAKE_SOURCES`. `next_wake(&AppState)` is the
  minimum over the entries of `SessionState.sim` whose `mode` is `Running` of the time of the next owed step, and `None` when every entry is
  `Paused` or absent (Stopped). It is a function of state and stores no value. `sim.pause`, `sim.stop` and a `Running` job end withdraw the
  contribution by changing `mode` or removing the entry; no `sim.*` command emits a `TimerRequest` (ADR-0149 item 3).
- **`sim_next_wake` as a definition (WG-6739).** The time of the next owed step of a `Running` entry is the least millisecond `Now` at which `steps_owed` (`sandbox-control.md` section 1) is at least one: `Now * 1000 * step_rate - tick_accounted >= 1000000`, that is `Now = ceil((tick_accounted + 1000000) / (1000 * step_rate))` (exact integer arithmetic; `tick_accounted` is not negative, since it is set to `now_us * step_rate` by `sim.play`, advanced by whole steps and set to `0` by `sim.init`, so the dividend and divisor are positive and `/` is the floor of the rounded-up quotient). A `Paused` entry contributes nothing. The wake is the least contribution, as in `anim_next_wake` (`animation/time.md` section 8), through `wake.at_ms` (`architecture/transition.md` section 2.3) for the `Timestamp` range.

```noema sim.next_wake
def sim_next_wake :: app_state -> option(timestamp).
sim_next_wake(State) :=
    Sessions is map.values(sim(session(State))),
    wake.min_of(wake.some_of(array.tabulate(array.len(Sessions), I, sim.session_wake(array.at(Sessions, I))), 0, array.empty()), 0, None()).

def sim.session_wake :: sim_session -> option(timestamp).
sim.session_wake(S) :=
    case(mode(S), [ Running() => wake.at_ms(sim.next_step_ms(tick_accounted(state(S)), step_rate(config(state(S))))), Paused() => None() ]).

def sim.next_step_ms :: i128 -> u32 -> int.
sim.next_step_ms(Accounted, StepRate) := (Accounted + 1000000 + (1000 * StepRate) - 1) / (1000 * StepRate).
```

- **Tick subscriber `sim` (ADR-0149 item 4).** PHY registers the `TickSubscriber` named `sim` in `TICK_SUBSCRIBERS`. `on_tick(AppState, now)` visits
  the `Running` entries of `SessionState.sim` in `ActorId` order and runs the integer accounting of `sandbox-control.md` §1 for each (ADR-0616). It reads and writes only
  `SessionState.sim`.
- **`sim_on_tick` as a definition (WG-6739).** The tick subscriber of the bullet above, written out from `sandbox-control.md` section 1 and `sim-jobs.md` section 4. `sim_on_tick(State, NowC)` visits the entries of `SessionState.sim` in `ActorId` order (the key order of the map) and returns `Ok` of the final state and the concatenation, in that order, of the effects the visits returned. It never returns an `Err`: an actor whose `sim.step` fails keeps its session and the failure is a `Log` effect, so the tick is not failed by it (`architecture/state-model.md` section 2.4, ledger WG-6746, Q13). An entry is visited only while its `mode` is `Running` **and** it has no running job (`SimSession.job` is `None`): a tick that finds a job keeps `tick_accounted` and owes nothing (`sim-jobs.md` section 4), and a `Paused` entry ignores the tick and its accounting does not move (`cmd:sim.pause`). For a visited entry the owed step count is `sandbox.steps_owed(tick_accounted, now_us, step_rate, MAX_STEPS_PER_COMMAND)` with `now_us = NowC * 1000` (`sandbox.now_us`), a count of `0` leaves the entry and the state as they are (a `sim.step` of count 0 is a no-op, and a `now_us` earlier than the accounted time owes nothing), and a count above `0` runs `cmd:sim.step` with that count for that actor (`cmd:sim.step(Count, Actor, Requester, State)`, the table above, with the state the earlier visits left; `Requester` is the `CommandId` of the `app.tick` command that the dispatch passes to every subscriber, ledger WG-6756, question 3). **A failing `sim.step` fails only that actor's sim job** (ledger WG-6746, Q13): the subscriber leaves that actor's `SimSession` unchanged (the state the earlier visits left, with `tick_accounted` and the pending queue as they were) and records the error as the effect `Log` of level `Error`, source `sim`, whose message names the code; the visit returns `Ok`, so `sim_on_tick` returns no `Err` and the tick itself succeeds (timers fire, playback advances, the other actors are visited). The same failure recurs at the next tick while the session is `Running`, since nothing was accounted, until the cause is removed or the session paused. When the step succeeds its effects are appended, and, when the steps ran inline (the count is at most `INLINE_STEP_LIMIT` and the simulation is within the inline limits, rows 10 and 15 of the table), `tick_accounted` of the entry is advanced by `steps * 1_000_000` (`sandbox.accounted_next`), the steps actually run. When the steps started a job instead (row 10), the tick does not advance `tick_accounted`: `sim-jobs.md` section 3 leaves the session unchanged except for the job slot, a tick that finds a job keeps `tick_accounted` (`sim-jobs.md` section 4), and `tick_accounted` is advanced once, when the job's output state is applied (`sim-jobs.md` section 5 replaces the state by the output; ledger WG-6746, Q11, which answers question 11 of ledger WG-6739), so `sim.tick_job_state(State2, Actor, Steps)` is `State2`, the state row 10 returned (the job slot set) with the job's `accounts_ticks` set to `true` (`sim.with_accounts_ticks`, ADR-1164 item 2). The advance is then made by the row of `cmd:effect.result` for a `Step` output (`architecture/effects-jobs.md`, ADR-1164), which advances `tick_accounted` by `steps * 1_000_000` when the flag is set. The functions that the table of `cmd:sim.step` names and that are stated by one line of the text are blocks below: `sim.exists`, `sim.job_active`, `sim.step_index` and `sim.over_inline_limits` (the particle and constraint counts of `performance.md` section 2 against `limit.inline_particle_limit` and `limit.inline_constraint_limit`). The setters are those of `architecture/state-model.md` section 10 and of this section.

```noema sim.tick
def sim.exists :: app_state -> actor_id -> bool.
sim.exists(State, Actor) := map.has(sim(session(State)), Actor).

def sim.has_job :: sim_session -> bool.
sim.has_job(S) := case(job(S), [ Some(_) => true, None() => false ]).

def sim.job_active :: app_state -> actor_id -> bool.
sim.job_active(State, Actor) :=
    case(sim_session.lookup(State, Actor), [ None() => false, Some(S) => sim.has_job(S) ]).

def sim.step_index :: app_state -> actor_id -> u64.
sim.step_index(State, Actor) := step(state(map.get(sim(session(State)), Actor))).

def sim.over_inline_limits :: app_state -> actor_id -> bool.
sim.over_inline_limits(State, Actor) :=
    case(sim_session.lookup(State, Actor),
         [ None() => false
         , Some(S) => ( array.len(particles(state(S))) > limit.inline_particle_limit or array.len(constraints(state(S))) > limit.inline_constraint_limit ) ]).

def sim_session.with_state :: sim_session -> sim_state -> sim_session.
sim_session.with_state(S, Value) :=
    SimSession(scope(S), mode(S), Value, bodies(S), constraint_keys(S), pending(S), recording(S), event_log(S), job(S)).

def sim_state.with_tick_accounted :: sim_state -> i128 -> sim_state.
sim_state.with_tick_accounted(S, Value) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), Value, bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim.with_accounted :: app_state -> actor_id -> i128 -> app_state.
sim.with_accounted(State, Actor, Value) :=
    case(sim_session.lookup(State, Actor),
         [ None() => State
         , Some(S) => app_state.with_session(State, session_state.with_sim(session(State), map.insert(sim(session(State)), Actor, sim_session.with_state(S, sim_state.with_tick_accounted(state(S), Value))))) ]).

def sim.tick_due :: sim_session -> bool.
sim.tick_due(S) := case(mode(S), [ Running() => \+ sim.has_job(S), Paused() => false ]).

def sim.tick_steps :: sim_session -> timestamp -> u64.
sim.tick_steps(S, NowC) :=
    sandbox.steps_owed(tick_accounted(state(S)), sandbox.now_us(ui.ts(NowC)), step_rate(config(state(S))), limit.max_steps_per_command).

def sim.count_of :: int -> u32.
sim.count_of(X) := X.

def sim.tick_stepped :: app_state -> actor_id -> u64 -> i128 -> app_state -> app_state.
sim.tick_stepped(Before, Actor, Steps, Accounted0, After) :=
    ( Steps > limit.inline_step_limit or sim.over_inline_limits(Before, Actor)
      -> sim.tick_job_state(After, Actor, Steps)
      ; sim.with_accounted(After, Actor, sandbox.accounted_next(Accounted0, Steps)) ).

def sim.tick_job_state :: app_state -> actor_id -> u64 -> app_state.
sim.tick_job_state(After, Actor, _) :=
    case(sim_session.lookup(After, Actor), [ None() => After, Some(S) => sim.with_session_of(After, Actor, sim.with_accounts_ticks(S)) ]).

def sim.with_accounts_ticks :: sim_session -> sim_session.
sim.with_accounts_ticks(S) :=
    SimSession(scope(S), mode(S), state(S), bodies(S), constraint_keys(S), pending(S), recording(S), event_log(S),
               case(job(S), [ Some(J) => Some(SimJob(job(J), kind(J), start_hash(J), steps(J), captured_inputs(J), recording(J), true)), None() => None() ])).

def sim.tick_error_effects :: str -> array(effect).
sim.tick_error_effects(E) :=
    [ Log(LogRecord(Error(), "sim", str.concat("The simulation step of a tick failed: ", E))) ].

def sim.tick_accounted_of :: app_state -> actor_id -> i128.
sim.tick_accounted_of(State, Actor) :=
    case(sim_session.lookup(State, Actor), [ None() => 0, Some(S) => tick_accounted(state(S)) ]).

def sim.tick_run :: app_state -> array(effect) -> actor_id -> u64 -> command_id -> result(pair(app_state, array(effect)), str).
sim.tick_run(State, Effects, Actor, Steps, Requester) :=
    case(cmd:sim.step(sim.count_of(Steps), Actor, Requester, State),
         [ Err(E) => Ok(( State, array.concat(Effects, sim.tick_error_effects(E)) ))
         , Ok(R) => Ok(( sim.tick_stepped(State, Actor, Steps, sim.tick_accounted_of(State, Actor), fst(R)),
                         array.concat(Effects, snd(R)) )) ]).

def sim.tick_one :: timestamp -> command_id -> app_state -> array(effect) -> actor_id -> result(pair(app_state, array(effect)), str).
sim.tick_one(NowC, Requester, State, Effects, Actor) :=
    case(sim_session.lookup(State, Actor),
         [ None() => Ok(( State, Effects ))
         , Some(S) =>
             (   (\+ sim.tick_due(S)) -> Ok(( State, Effects ))
             ;   sim.tick_steps(S, NowC) == 0 -> Ok(( State, Effects ))
             ;   sim.tick_run(State, Effects, Actor, sim.tick_steps(S, NowC), Requester) ) ]).

def sim.tick_fold :: timestamp -> command_id -> result(pair(app_state, array(effect)), str) -> actor_id -> result(pair(app_state, array(effect)), str).
sim.tick_fold(NowC, Requester, Acc, Actor) :=
    case(Acc, [ Err(E) => Err(E), Ok(P) => sim.tick_one(NowC, Requester, fst(P), snd(P), Actor) ]).

def sim_on_tick :: app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
sim_on_tick(State, NowC, Requester) :=
    array.fold(sim.tick_fold(NowC, Requester), Ok(( State, tick.no_effects )), map.keys(sim(session(State)))).
```

- **The validation of `pending` as definitions (WG-6746).** Rows 5 to 9 of the table of `cmd:sim.step` test five failure kinds of the queued inputs (`sim-state.md` section 5), and the table's row order decides which error a list returns: the first of rows 5 to 9 whose kind occurs in any input wins, whatever the position of that input in the list (ledger WG-6746, Q14). Each predicate holds when some input of `pending(session)` has the kind. The kinds are read from the text of `sim-state.md` section 5 and `errors.md` section 2.2:
  - `sim.pending_invalid` (`err:sim.input_invalid`): an input with a non-finite number (a force, an impulse or its `at`, a transform, an anchor or driver position, a poke amount); an `ApplyForce` whose length `|force|` is above `limit.max_force_acceleration * mass` of its body (`sim-state.md` section 5, last bullet); a second `SetColliderTarget` that names a body a first one names (a collider names the body its `follows` is, `sim-state.md` section 2 `ColliderFollow::Rigid`).
  - `sim.pending_out_of_range` (`err:sim.input_out_of_range`): an `ApplyForce` whose `steps` is outside `1..=limit.max_applied_steps`, and an anchor target index (`SetAnchorTarget`, `ReleaseAnchor`) outside `anchor_targets` (`errors.md` section 2.2, `err:sim.anchor_not_found` row).
  - `sim.pending_body_missing` (`err:sim.body_not_found`): an input with a `BodyRef` (`ApplyForce`, `ApplyImpulse`, `SetDriverTarget`) whose index is not a rigid body or a particle of the state (`sim-state.md` section 5, first bullet).
  - `sim.pending_body_not_dynamic` (`err:sim.body_not_dynamic`): an `ApplyForce` or `ApplyImpulse` whose body exists and is not dynamic. A dynamic body has a positive mass, so a positive `inv_mass`, and `inv_mass` is `0.0` for `Kinematic`, `Static`, pinned and driven entities (`bodies.md` sections 3.1 and 3.2).
  - `sim.pending_collider_not_kinematic` (`err:sim.collider_not_kinematic`): a `SetColliderTarget` whose collider is not kinematic, that is whose owner body (`sim.collider_body`, a rigid body) is not `Kinematic` in the body table (`body.motion`, section 1.3; ADR-1165). A collider that follows a particle or is `Fixed` has no such owner and is not kinematic. The mass behind `sim.body_mass` is the stored mass of the table, so the force bound compares against the authored mass (ADR-1165).
  The codes that no row of the table has (`err:sim.body_not_driven`, `err:sim.field_not_found`, `err:sim.field_cell_out_of_range`, `err:sim.collider_not_found`) are checked when the input is queued (`cmd:sim.set_driver`, `cmd:sim.poke_water`, `cmd:sim.move_collider`), so the step does not test them (ledger WG-6746, row R15).

```noema sim.pending
def sim.vacant_state :: sim_state.
sim.vacant_state := SimState(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false), 0, [], [], [], [], 0, map.empty(), map.empty(), [], [], [], map.empty(), [], [], [], Diagnostics(0, 0, 0, 0, 0)).

def sim.sim_state_of :: app_state -> actor_id -> sim_state.
sim.sim_state_of(State, Actor) :=
    case(sim_session.lookup(State, Actor), [ None() => sim.vacant_state, Some(S) => state(S) ]).

def sim.pending_of :: app_state -> actor_id -> array(sim_input).
sim.pending_of(State, Actor) := case(sim_session.lookup(State, Actor), [ None() => sim.no_pending, Some(S) => pending(S) ]).

def sim.ref_exists :: sim_state -> body_ref -> bool.
sim.ref_exists(S, B) :=
    case(B, [ Rigid(I) => I < array.len(rigids(S)), Particle(I) => I < array.len(particles(S)) ]).

def sim.ref_inv_mass :: sim_state -> body_ref -> f64.
sim.ref_inv_mass(S, B) :=
    case(B, [ Rigid(I) => inv_mass(array.at(rigids(S), I)), Particle(I) => inv_mass(array.at(particles(S), I)) ]).

def sim.ref_dynamic :: sim_state -> body_ref -> bool.
sim.ref_dynamic(S, B) := sim.ref_inv_mass(S, B) > 0.0.

def sim.input_body :: sim_input -> option(body_ref).
sim.input_body(I) :=
    case(I, [ ApplyForce(B, _, _) => Some(B), ApplyImpulse(B, _, _) => Some(B), SetDriverTarget(B, _) => Some(B),
              SetColliderTarget(_, _) => None(), SetAnchorTarget(_, _) => None(), SetForceFields(_) => None(),
              FieldPoke(_, _, _) => None(), ReleaseForces() => None(), ReleaseAnchor(_) => None() ]).

def sim.input_dynamic_target :: sim_input -> option(body_ref).
sim.input_dynamic_target(I) :=
    case(I, [ ApplyForce(B, _, _) => Some(B), ApplyImpulse(B, _, _) => Some(B),
              SetDriverTarget(_, _) => None(), SetColliderTarget(_, _) => None(), SetAnchorTarget(_, _) => None(),
              SetForceFields(_) => None(), FieldPoke(_, _, _) => None(), ReleaseForces() => None(), ReleaseAnchor(_) => None() ]).

def sim.collider_body :: sim_state -> u32 -> option(u32).
sim.collider_body(S, C) :=
    ( C < array.len(colliders(S))
      -> case(follows(array.at(colliders(S), C)), [ Rigid(B) => Some(B), Fixed() => None(), Particle(_) => None() ])
      ; None() ).

def sim.target_body :: sim_state -> sim_input -> option(u32).
sim.target_body(S, I) :=
    case(I, [ SetColliderTarget(C, _) => sim.collider_body(S, C),
              ApplyForce(_, _, _) => None(), ApplyImpulse(_, _, _) => None(), SetAnchorTarget(_, _) => None(),
              SetDriverTarget(_, _) => None(), SetForceFields(_) => None(), FieldPoke(_, _, _) => None(),
              ReleaseForces() => None(), ReleaseAnchor(_) => None() ]).

def sim.same_target_before :: sim_state -> array(sim_input) -> int -> int -> bool.
sim.same_target_before(S, Inputs, K, J) :=
    ( J < K and option.is_some(sim.target_body(S, array.at(Inputs, K)))
      -> sim.target_body(S, array.at(Inputs, J)) == sim.target_body(S, array.at(Inputs, K))
      ; false ).

def sim.second_target :: sim_state -> array(sim_input) -> int -> bool.
sim.second_target(S, Inputs, K) := array.any(array.range(0, K), sim.same_target_before(S, Inputs, K)).

def sim.force_over_bound :: sim_state -> body_table -> body_ref -> v3 -> bool.
sim.force_over_bound(S, Table, B, F) :=
    ( sim.ref_exists(S, B) and sim.ref_dynamic(S, B)
      -> case(B, [ Rigid(_) => f64.sqrt(v3.dot(F, F)) > (f64.from_int(limit.max_force_acceleration) * sim.body_mass(Table, B)),
                   Particle(_) => (f64.sqrt(v3.dot(F, F)) * sim.ref_inv_mass(S, B)) > f64.from_int(limit.max_force_acceleration) ])
      ; false ).

def sim.input_malformed :: sim_state -> body_table -> sim_input -> bool.
sim.input_malformed(S, Table, I) :=
    case(I, [ ApplyForce(B, F, _) => (\+ v3.finite(F)) or sim.force_over_bound(S, Table, B, F),
              ApplyImpulse(_, V, At) => (\+ v3.finite(V)) or case(At, [ Some(P) => \+ v3.finite(P), None() => false ]),
              SetColliderTarget(_, T) => \+ transform.finite(T),
              SetAnchorTarget(_, P) => \+ v3.finite(P),
              SetDriverTarget(_, P) => \+ v3.finite(P),
              FieldPoke(_, _, A) => \+ f64.finite(A),
              SetForceFields(_) => false, ReleaseForces() => false, ReleaseAnchor(_) => false ]).

def sim.input_bad_at :: sim_state -> body_table -> array(sim_input) -> int -> bool.
sim.input_bad_at(S, Table, Inputs, K) := sim.input_malformed(S, Table, array.at(Inputs, K)) or sim.second_target(S, Inputs, K).

def sim.input_out_of_range :: sim_state -> sim_input -> bool.
sim.input_out_of_range(S, I) :=
    case(I, [ ApplyForce(_, _, N) => N < 1 or N > limit.max_applied_steps,
              SetAnchorTarget(T, _) => T >= array.len(anchor_targets(S)),
              ReleaseAnchor(T) => T >= array.len(anchor_targets(S)),
              ApplyImpulse(_, _, _) => false, SetColliderTarget(_, _) => false, SetDriverTarget(_, _) => false,
              SetForceFields(_) => false, FieldPoke(_, _, _) => false, ReleaseForces() => false ]).

def sim.input_body_missing :: sim_state -> sim_input -> bool.
sim.input_body_missing(S, I) :=
    case(sim.input_body(I), [ Some(B) => \+ sim.ref_exists(S, B), None() => false ]).

def sim.input_body_not_dynamic :: sim_state -> sim_input -> bool.
sim.input_body_not_dynamic(S, I) :=
    case(sim.input_dynamic_target(I), [ Some(B) => sim.ref_exists(S, B) and \+ sim.ref_dynamic(S, B), None() => false ]).

def sim.input_not_kinematic :: sim_state -> body_table -> sim_input -> bool.
sim.input_not_kinematic(S, Table, I) :=
    case(I, [ SetColliderTarget(C, _) => \+ sim.collider_kinematic(S, Table, C),
              ApplyForce(_, _, _) => false, ApplyImpulse(_, _, _) => false, SetAnchorTarget(_, _) => false,
              SetDriverTarget(_, _) => false, SetForceFields(_) => false, FieldPoke(_, _, _) => false,
              ReleaseForces() => false, ReleaseAnchor(_) => false ]).

def sim.pending_invalid :: app_state -> actor_id -> bool.
sim.pending_invalid(State, Actor) :=
    array.any(array.range(0, array.len(sim.pending_of(State, Actor))),
              sim.input_bad_at(sim.sim_state_of(State, Actor), sim.body_table(State, Actor), sim.pending_of(State, Actor))).

def sim.pending_out_of_range :: app_state -> actor_id -> bool.
sim.pending_out_of_range(State, Actor) :=
    array.any(sim.pending_of(State, Actor), sim.input_out_of_range(sim.sim_state_of(State, Actor))).

def sim.pending_body_missing :: app_state -> actor_id -> bool.
sim.pending_body_missing(State, Actor) :=
    array.any(sim.pending_of(State, Actor), sim.input_body_missing(sim.sim_state_of(State, Actor))).

def sim.pending_body_not_dynamic :: app_state -> actor_id -> bool.
sim.pending_body_not_dynamic(State, Actor) :=
    array.any(sim.pending_of(State, Actor), sim.input_body_not_dynamic(sim.sim_state_of(State, Actor))).

def sim.pending_collider_not_kinematic :: app_state -> actor_id -> bool.
sim.pending_collider_not_kinematic(State, Actor) :=
    array.any(sim.pending_of(State, Actor), sim.input_not_kinematic(sim.sim_state_of(State, Actor), sim.body_table(State, Actor))).

def sim.constraint_key_table :: app_state -> actor_id -> constraint_key_table.
sim.constraint_key_table(State, Actor) :=
    case(sim_session.lookup(State, Actor), [ None() => ConstraintKeyTable(array.empty()), Some(S) => constraint_keys(S) ]).

def sim.body_table :: app_state -> actor_id -> body_table.
sim.body_table(State, Actor) :=
    case(sim_session.lookup(State, Actor), [ None() => BodyTable(array.empty(), array.empty()), Some(S) => bodies(S) ]).
```

(For a particle the bound is the acceleration form `|force| * inv_mass > MAX_FORCE_ACCELERATION` and no mass is read, as ADR-1166 decides and `physics/bodies.md` section 3.1 supports; a rigid body keeps the mass form with its table mass, ADR-1165.)

- `Stopped` is the absence of a `SimSession`. `sim.init` creates one in `Paused`; `sim.stop` removes it. An absent entry reads as: `sim.job_active` and `sim.over_inline_limits` false; the state transformers (`sim.with_accounted`, `sim.tick_job_state`, `sim.stepped_state`) return the state unchanged; `sim.run_result` is `Err` of `sim.not_initialised`, the code of the entity (`sim.recorded_bytes` is `0`, `sim.step_bytes` the empty array, `sim.job_started_session` is `None`, so the state is unchanged); the readers of its parts read the empty values (`sim.vacant_state`, the empty body and constraint-key tables, `sim.no_pending`); and `sim.tick_one` leaves an absent entry alone.
- `Scene` scope builds a `SceneBuildInput` (`sim-state.md` §4.4) assembled by ENV, with one `InstanceBuild` per asset instance in ENV's instance order (ENV `scene` rules); instance
  bodies are numbered in that order after the asset's own bodies. The scene's own `SimConfig` default is the one given to `sim.init`.

### 1.4 Arguments and receipts

```rust
pub struct BodySetArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub node: Id<Node>, pub body: PhysicsBody }
pub struct BodyRemoveArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub node: Id<Node> }
pub struct ColliderAddArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub owner: ColliderOwner, pub shape: ColliderShape, pub local: Transform, pub role: ColliderRole, pub material: Option<PhysicalMaterial>, pub layer: u32, pub mask: u32 }
pub struct ColliderSetArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub collider: Id<Collider>, pub value: ColliderValue }
pub struct ColliderRemoveArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub collider: Id<Collider> }
pub struct ConstraintAddArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub kind: ConstraintAuthored, pub break_force: Option<f64> }
pub struct ConstraintSetArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub constraint: Id<Constraint>, pub value: ConstraintAuthoredValue }
pub struct ConstraintRemoveArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub constraint: Id<Constraint> }

pub struct SimInitArgs { pub scope: SimScope, pub config: SimConfig }
pub struct SimScopeArgs {}                                  // session-scoped commands; the single session of the actor
pub struct SimPlayArgs { pub now: Timestamp }               // sim.play: the play time, recorded with the command (sandbox-control.md §1)
pub struct SimStepArgs { pub count: u32 }                   // 0..=MAX_STEPS_PER_COMMAND; 0 is a no-op (sim-jobs.md §8)
pub struct SimSetConfigArgs { pub config: SimConfig }
pub struct ApplyForceArgs { pub body: BodyId, pub force: Vec3, pub steps: u32, pub at_step: u64 }
pub struct ApplyImpulseArgs { pub body: BodyId, pub impulse: Vec3, pub at: Option<Vec3>, pub at_step: u64 }
pub struct MoveColliderArgs { pub collider: ColliderId, pub transform: Transform, pub at_step: u64 }   // ColliderId: sandbox-control.md §2; resolved to an index at command time
pub struct DragAttachmentArgs { pub anchor: AnchorRef, pub position: Vec3, pub at_step: u64 }
pub struct DragReleaseArgs { pub anchor: AnchorRef, pub at_step: u64 }
pub struct MaterialSetArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub material: PhysicalMaterial }
pub struct ForceDefaultSetArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub fields: Vec<ForceField> }
pub struct SetDriverArgs { pub body: BodyId, pub position: Vec3 }   // `BodyId` of `sandbox-control.md` §2; resolved to `BodyRef` at command time
pub struct SetForceFieldsArgs { pub fields: Vec<ForceField> }
pub struct PokeWaterArgs { pub field: u32, pub cell: [u32; 2], pub amount: f64 }
pub struct RecordStartArgs { pub frames: bool }
pub struct ReplayArgs { pub recording: ContentHash }
pub struct BakeArgs { pub recording: ContentHash, pub selection: BakeSelection }
pub struct LoadRecordingArgs { pub recording: ContentHash }
pub struct PinBakedArgs { pub project: Id<Project>, pub baked: ContentHash }   // cmd:sim.pin_baked, recording-modes.md §4.5

pub enum PhysicsReceipt { MaterialSet, ForceDefaultSet, BodySet { node: Id<Node>, replaced: bool }, BodyRemoved { node: Id<Node> }, ColliderAdded { collider: Id<Collider> }, ColliderSet { collider: Id<Collider> }, ColliderRemoved { collider: Id<Collider> }, ConstraintAdded { constraint: Id<Constraint> }, ConstraintSet { constraint: Id<Constraint> }, ConstraintRemoved { constraint: Id<Constraint> } }
/// One `TriggerEntered` event of the run, with the ENV object that owns the trigger collider (`sim-state.md` §4.4 step 4).
pub struct TriggerEntry { pub step: u64, pub collider: u32, pub body: BodyRef, pub owner_object: Option<Id<SceneObject>> }
pub enum SimReceipt { Initialised { bodies: u32, particles: u32, constraints: u32, colliders: u32 }, Stepped { step: u64, events: u32, triggers: Vec<TriggerEntry> }, RecordingStopped { hash: ContentHash }, BakedPinned { hash: ContentHash }, JobStarted { job: JobId } }
```

- `Id<Project>`, `Id<T>`, `Document`, `Asset`, `Node`, `Bone`, `Scene` are owned elsewhere (DATA, PER, ENV, RIG).
- `ColliderValue` is `Collider` without `id`; its `owner` may be changed by `physics.collider_set`.
- `ConstraintAuthored` is the authored form of `Constraint` (`constraints.md` §1), whose endpoints are `ConstraintRef` values, with
  `break_force` as in `ConstraintAddArgs`. `ConstraintAuthoredValue` is the same shape without the id.
- `RecordingBuilder` is the in-progress `SimRecording` of `recording-modes.md` §2 (the fields other than `hash`, with the checkpoints and
  inputs appended so far).
- Every receipt is returned in `CommandReceipt` (ARCH) as the `Physics`/`Sim` variant.

## 2. Authored commands (`physics.*`)

### cmd:physics.body_set — Set the physics body of a node

- **Satisfies:** REQ-PHY-004, REQ-PHY-005, REQ-PHY-042
- **Gating:** REQ-PHY-004, REQ-PHY-005, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `BodySetArgs`
- **Result:** `PhysicsReceipt::BodySet { node, replaced }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:node.not_found` (DATA), `err:physics.invalid_parameter` (`path` names the field), `err:physics.infinite_volume`, `err:physics.degenerate_chain`, `err:physics.articulated_missing_collider`, `err:physics.degenerate_inertia`, `err:physics.limit_exceeded`
- **Undo:** One undo step restores the previous `PhysicsBody` of the node, or its absence.
- **Surfaces:** MCP tool `physics_body_set`; CLI `eidovra physics body set`. UI: the properties panel of a node binds to this command (UI owner names the control).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-PHY-042` |
| 7 | `body.invalid_parameter(Body)` | `err:physics.invalid_parameter` | `REQ-PHY-004` |
| 8 | `body.infinite_volume(State, Document, Asset, Node, Body)` | `err:physics.infinite_volume` | `REQ-PHY-005` |
| 9 | `body.degenerate_chain(State, Document, Asset, Node, Body)` | `err:physics.degenerate_chain` | `REQ-PHY-004` |
| 10 | `body.articulated_missing_collider(State, Document, Asset, Node, Body)` | `err:physics.articulated_missing_collider` | `REQ-PHY-004` |
| 11 | `body.degenerate_inertia(State, Document, Asset, Node, Body)` | `err:physics.degenerate_inertia` | `REQ-PHY-005` |
| 12 | `body.over_limit(State, Document, Asset, Node, Body)` | `err:physics.limit_exceeded` | `REQ-PHY-004` |
| 13 | `true` | `ok(physics.body_set_state(State, Document, Asset, Node, Body), BodySet(Node, physics.body_existed(State, Document, Asset, Node)), [])` | `REQ-PHY-004`, `REQ-PHY-005`, `REQ-PHY-042` |

Algorithm: gates (`project`, `document`, `asset`, `node` lookup); validate `body` (`bodies.md` §7); replace the component under
`ComponentKey::PhysicsBody` (DATA `component.set` path); for `Kinematic`/`Static` motion require no `FromDensity` infinite-volume collider;
`drag_area` default computed when absent in the payload (`bodies.md` §2) is stored explicitly.

### cmd:physics.body_remove — Remove the physics body of a node

- **Satisfies:** REQ-PHY-004, REQ-PHY-042
- **Gating:** REQ-PHY-004, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> }`
- **Result:** `PhysicsReceipt::BodyRemoved { node }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:node.not_found` (DATA), `err:physics.body_not_found`
- **Undo:** Restores the body.
- **Surfaces:** MCP tool `physics_body_remove`; CLI `eidovra physics body remove`. UI: as `physics.body_set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-PHY-042` |
| 7 | `\+ node.has_body(State, Document, Asset, Node)` | `err:physics.body_not_found` | `REQ-PHY-004` |
| 8 | `true` | `ok(physics.body_removed_state(State, Document, Asset, Node), BodyRemoved(Node), [])` | `REQ-PHY-004`, `REQ-PHY-042` |

`physics.body_removed_state` removes only the body component; colliders and constraints that name the node are kept (the paragraph after the Surfaces line).

Colliders and constraints that name the node are kept; they become fixed (static) collider owners and orphaned constraints. Orphaned
constraints are rejected at build (`err:physics.constraint_endpoint_not_found`); the command does not cascade.

### cmd:physics.collider_add — Add a collider to a node or bone

- **Satisfies:** REQ-PHY-006, REQ-PHY-007, REQ-PHY-042
- **Gating:** REQ-PHY-006, REQ-PHY-007, REQ-PHY-042
- **Effects:** none
- **Limits:** limit.max_colliders
- **Payload:** `ColliderAddArgs` (the owner is a node or a bone of the asset; `owner` is `ColliderOwner`)
- **Result:** `PhysicsReceipt::ColliderAdded { collider }` (the new id from the authored allocator, contracts §6.2)
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.collider_owner_not_found`, `err:physics.collider_invalid_shape`, `err:physics.degenerate_capsule`, `err:physics.plane_requires_static`, `err:physics.invalid_parameter`, `err:physics.limit_exceeded`
- **Undo:** One undo step removes the collider. The allocated counter is not restored.
- **Surfaces:** MCP tool `physics_collider_add`; CLI `eidovra physics collider add`. UI: the collider tool of the viewport binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ collider.owner_in_asset(State, Document, Asset, Owner)` | `err:physics.collider_owner_not_found` | `REQ-PHY-006` |
| 7 | `collider.invalid_shape(Shape)` | `err:physics.collider_invalid_shape` | `REQ-PHY-006` |
| 8 | `collider.degenerate_capsule(Shape)` | `err:physics.degenerate_capsule` | `REQ-PHY-006` |
| 9 | `collider.plane_not_static(State, Document, Asset, Owner, Shape)` | `err:physics.plane_requires_static` | `REQ-PHY-007` |
| 10 | `collider.parameter_invalid(Shape, Local, Material, Layer, Mask)` | `err:physics.invalid_parameter` | `REQ-PHY-006` |
| 11 | `asset.collider_count(State, Document, Asset) >= limit.max_colliders` | `err:physics.limit_exceeded` | `REQ-PHY-006` |
| 12 | `true` | `ok(physics.collider_added_state(State, Replica, Document, Asset, Owner, Shape, Local, Role, Material, Layer, Mask), ColliderAdded(physics.collider_id(State, Replica)), [])` | `REQ-PHY-006`, `REQ-PHY-007`, `REQ-PHY-042` |

The collider limit of the asset is `MAX_COLLIDERS` of sim-state.md section 8 (`limit.max_colliders`), the only limit a new collider changes; `err:physics.limit_exceeded` of this command is that limit.

### cmd:physics.collider_set — Replace a collider's payload

- **Satisfies:** REQ-PHY-006, REQ-PHY-007, REQ-PHY-042
- **Gating:** REQ-PHY-006, REQ-PHY-007, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `ColliderSetArgs`
- **Result:** `PhysicsReceipt::ColliderSet { collider }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.collider_not_found`, `err:physics.collider_owner_not_found`, `err:physics.collider_invalid_shape`, `err:physics.degenerate_capsule`, `err:physics.plane_requires_static`, `err:physics.invalid_parameter`
- **Undo:** Restores the previous payload.
- **Surfaces:** MCP tool `physics_collider_set`; CLI `eidovra physics collider set`. UI: the collider inspector binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ asset.has_collider(State, Document, Asset, Collider)` | `err:physics.collider_not_found` | `REQ-PHY-006` |
| 7 | `\+ collider.owner_in_asset(State, Document, Asset, collider.value_owner(Value))` | `err:physics.collider_owner_not_found` | `REQ-PHY-006` |
| 8 | `collider.invalid_shape(collider.value_shape(Value))` | `err:physics.collider_invalid_shape` | `REQ-PHY-006` |
| 9 | `collider.degenerate_capsule(collider.value_shape(Value))` | `err:physics.degenerate_capsule` | `REQ-PHY-006` |
| 10 | `collider.plane_not_static(State, Document, Asset, collider.value_owner(Value), collider.value_shape(Value))` | `err:physics.plane_requires_static` | `REQ-PHY-007` |
| 11 | `collider.parameter_invalid(Value)` | `err:physics.invalid_parameter` | `REQ-PHY-006` |
| 12 | `true` | `ok(physics.collider_set_state(State, Document, Asset, Collider, Value), ColliderSet(Collider), [])` | `REQ-PHY-006`, `REQ-PHY-007`, `REQ-PHY-042` |

### cmd:physics.collider_remove — Remove a collider

- **Satisfies:** REQ-PHY-006, REQ-PHY-042
- **Gating:** REQ-PHY-006, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `ColliderRemoveArgs`
- **Result:** `PhysicsReceipt::ColliderRemoved { collider }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.collider_not_found`
- **Undo:** Restores the collider with its id.
- **Surfaces:** MCP tool `physics_collider_remove`; CLI `eidovra physics collider remove`. UI: delete key in the collider list binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ asset.has_collider(State, Document, Asset, Collider)` | `err:physics.collider_not_found` | `REQ-PHY-006` |
| 7 | `true` | `ok(physics.collider_removed_state(State, Document, Asset, Collider), ColliderRemoved(Collider), [])` | `REQ-PHY-006`, `REQ-PHY-042` |

### cmd:physics.constraint_add — Add a constraint

- **Satisfies:** REQ-PHY-013, REQ-PHY-014, REQ-PHY-042
- **Gating:** REQ-PHY-013, REQ-PHY-014, REQ-PHY-042
- **Effects:** none
- **Limits:** limit.max_constraints
- **Payload:** `ConstraintAddArgs`
- **Result:** `PhysicsReceipt::ConstraintAdded { constraint }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.constraint_endpoint_not_found`, `err:physics.constraint_same_endpoint`, `err:physics.invalid_parameter`, `err:physics.limit_exceeded`
- **Undo:** Removes the constraint.
- **Surfaces:** MCP tool `physics_constraint_add`; CLI `eidovra physics constraint add`. UI: the constraint tool binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `constraint.endpoint_missing(State, Document, Asset, Kind)` | `err:physics.constraint_endpoint_not_found` | `REQ-PHY-013` |
| 7 | `constraint.same_endpoint(Kind)` | `err:physics.constraint_same_endpoint` | `REQ-PHY-013` |
| 8 | `constraint.invalid_parameter(State, Document, Asset, Kind, BreakForce)` | `err:physics.invalid_parameter` | `REQ-PHY-013`, `REQ-PHY-014` |
| 9 | `asset.constraint_count(State, Document, Asset) >= limit.max_constraints` | `err:physics.limit_exceeded` | `REQ-PHY-013` |
| 10 | `true` | `ok(physics.constraint_added_state(State, Replica, Document, Asset, Kind, BreakForce), ConstraintAdded(physics.constraint_id(State, Replica)), [])` | `REQ-PHY-013`, `REQ-PHY-014`, `REQ-PHY-042` |

`constraint.invalid_parameter` is the `Rules` paragraph: `break_force` in `(0, MAX_BREAK_FORCE]`, the `damping` of a `Distance` in `[0, 100]`, compliance `>= 0`, `Hinge` axes non-zero, a `Hinge` endpoint is a rigid body. A `Hinge` endpoint that is not a rigid body is `err:physics.invalid_parameter`. "Every referenced node is in the asset (DATA R11)" is `constraint.endpoint_missing`.

Rules: every referenced node is in the asset (DATA R11); endpoints differ; `break_force` in `(0, MAX_BREAK_FORCE]`; the `damping` of a `Distance` in `[0, 100]`;
compliance `>= 0`; `Hinge` axes non-zero (normalised by the build); a `Hinge` endpoint is a rigid body.

### cmd:physics.constraint_set — Replace a constraint

- **Satisfies:** REQ-PHY-013, REQ-PHY-014, REQ-PHY-042
- **Gating:** REQ-PHY-013, REQ-PHY-014, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `ConstraintSetArgs`
- **Result:** `PhysicsReceipt::ConstraintSet { constraint }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.constraint_not_found`, `err:physics.constraint_endpoint_not_found`, `err:physics.constraint_same_endpoint`, `err:physics.invalid_parameter`
- **Undo:** Restores the previous payload.
- **Surfaces:** MCP tool `physics_constraint_set`; CLI `eidovra physics constraint set`. UI: the constraint inspector binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ asset.has_constraint(State, Document, Asset, Constraint)` | `err:physics.constraint_not_found` | `REQ-PHY-013` |
| 7 | `constraint.endpoint_missing(State, Document, Asset, constraint.value_kind(Value))` | `err:physics.constraint_endpoint_not_found` | `REQ-PHY-013` |
| 8 | `constraint.same_endpoint(constraint.value_kind(Value))` | `err:physics.constraint_same_endpoint` | `REQ-PHY-013` |
| 9 | `constraint.invalid_parameter(State, Document, Asset, constraint.value_kind(Value), constraint.value_break_force(Value))` | `err:physics.invalid_parameter` | `REQ-PHY-013`, `REQ-PHY-014` |
| 10 | `true` | `ok(physics.constraint_set_state(State, Document, Asset, Constraint, Value), ConstraintSet(Constraint), [])` | `REQ-PHY-013`, `REQ-PHY-014`, `REQ-PHY-042` |

### cmd:physics.constraint_remove — Remove a constraint

- **Satisfies:** REQ-PHY-013, REQ-PHY-042
- **Gating:** REQ-PHY-013, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `ConstraintRemoveArgs`
- **Result:** `PhysicsReceipt::ConstraintRemoved { constraint }`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found, err:document.not_open` (PER), `err:asset.not_found` (DATA), `err:physics.constraint_not_found`
- **Undo:** Restores the constraint with its id.
- **Surfaces:** MCP tool `physics_constraint_remove`; CLI `eidovra physics constraint remove`. UI: delete key in the constraint list binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-042` |
| 6 | `\+ asset.has_constraint(State, Document, Asset, Constraint)` | `err:physics.constraint_not_found` | `REQ-PHY-013` |
| 7 | `true` | `ok(physics.constraint_removed_state(State, Document, Asset, Constraint), ConstraintRemoved(Constraint), [])` | `REQ-PHY-013`, `REQ-PHY-042` |

### cmd:physics.material_set — Set the asset's default physical material

- **Satisfies:** REQ-PHY-050, REQ-PHY-057
- **Gating:** REQ-PHY-050, REQ-PHY-057
- **Effects:** none
- **Limits:** none
- **Payload:** `MaterialSetArgs`
- **Result:** `CommandReceipt::Physics(PhysicsReceipt::MaterialSet)`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:asset.not_found` (DATA), `err:document.not_found` (PER), `err:physics.invalid_parameter` (any field of `PhysicalMaterial` out of range, `forces-fields.md` §1), `err:sim.running` (a session of this asset is `Running`)
- **Undo:** restores the previous `PhysicsDefaults::material`.
- **Surfaces:** MCP tool `physics_material_set`; CLI `eidovra physics material set`. UI: the asset's physical-defaults panel (`frontend/workspaces/physics-experimentation.md` §8, event `physics.material_set`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-PHY-050` |
| 4 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-050` |
| 5 | `material.invalid(Material)` | `err:physics.invalid_parameter` | `REQ-PHY-050` |
| 6 | `sim.running_for_asset(State, Asset)` | `err:sim.running` | `REQ-PHY-057` |
| 7 | `true` | `ok(physics.material_set_state(State, Document, Asset, Material), receipt.material_set, [])` | `REQ-PHY-050`, `REQ-PHY-057` |

Replaces `PhysicsDefaults::material` (`forces-fields.md` §7b). A body without its own material reads the new value from the next build.

### cmd:physics.force_default_set — Set the asset's default force fields

- **Satisfies:** REQ-PHY-050, REQ-PHY-057
- **Gating:** REQ-PHY-050, REQ-PHY-057
- **Effects:** none
- **Limits:** limit.max_force_fields
- **Payload:** `ForceDefaultSetArgs`
- **Result:** `CommandReceipt::Physics(PhysicsReceipt::ForceDefaultSet)`
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:asset.not_found` (DATA), `err:document.not_found` (PER), `err:physics.invalid_parameter` (a field fails `forces-fields.md` §2 validation), `err:physics.limit_exceeded` (more than `MAX_FORCE_FIELDS`), `err:sim.running` (a session of this asset is `Running`)
- **Undo:** restores the previous `PhysicsDefaults::force_fields`.
- **Surfaces:** MCP tool `physics_force_default_set`; CLI `eidovra physics force-default set`. UI: the asset's physical-defaults panel, event `physics.force_default_set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-PHY-050` |
| 4 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-050` |
| 5 | `force_fields.invalid(Fields)` | `err:physics.invalid_parameter` | `REQ-PHY-050` |
| 6 | `array.len(Fields) > limit.max_force_fields` | `err:physics.limit_exceeded` | `REQ-PHY-050` |
| 7 | `sim.running_for_asset(State, Asset)` | `err:sim.running` | `REQ-PHY-057` |
| 8 | `true` | `ok(physics.force_default_set_state(State, Document, Asset, Fields), receipt.force_default_set, [])` | `REQ-PHY-050`, `REQ-PHY-057` |

Replaces `PhysicsDefaults::force_fields` (`forces-fields.md` §7b). A running session keeps its own `SimConfig::force_fields` until `sim.reset`.

## 3. Sandbox commands (`sim.*`)

Sandbox commands act on the session's single simulation. A command that needs a simulation when none exists returns
`err:sim.not_initialised`. Commands that queue an input return after appending to `pending`; the input takes effect at the next step. A step command whose
count needs a job returns `SimReceipt::JobStarted` and is governed by `sim-jobs.md`. While a job is active, every sandbox command
listed below that changes the session returns `err:sim.job_active`.

### cmd:sim.init — Build a simulation from an asset or scene

- **Satisfies:** REQ-PHY-033, REQ-PHY-011, REQ-PHY-036
- **Gating:** REQ-PHY-033, REQ-PHY-011, REQ-PHY-036
- **Effects:** none
- **Limits:** none
- **Payload:** `SimInitArgs`
- **Result:** `SimReceipt::Initialised { bodies, particles, constraints, colliders }`
- **Errors:** `err:asset.not_found` (DATA), `err:scene.not_found` (ENV), `err:physics.invalid_parameter`, `err:physics.limit_exceeded`, `err:physics.degenerate_inertia`, `err:physics.infinite_volume`, `err:physics.degenerate_chain`, `err:physics.articulated_missing_collider`, `err:physics.constraint_endpoint_not_found`, `err:sim.unstable_parameters`, `err:sim.recording_active`, `err:sim.job_active`
- **Undo:** None: session state.
- **Surfaces:** MCP tool `sim_init`; CLI `eidovra sim init`. UI: the sandbox panel's "start" action binds to this command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `scope.is_asset(Scope) and \+ scope.asset_exists(State, scope.asset(Scope))` | `err:asset.not_found` | `REQ-PHY-033` |
| 2 | `scope.is_scene(Scope) and \+ scope.scene_exists(State, scope.scene(Scope))` | `err:scene.not_found` | `REQ-PHY-033` |
| 3 | `build.first_error(State, Actor, Scope, Config) == physics_invalid_parameter` | `err:physics.invalid_parameter` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 4 | `build.first_error(State, Actor, Scope, Config) == physics_limit_exceeded` | `err:physics.limit_exceeded` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 5 | `build.first_error(State, Actor, Scope, Config) == physics_degenerate_inertia` | `err:physics.degenerate_inertia` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 6 | `build.first_error(State, Actor, Scope, Config) == physics_infinite_volume` | `err:physics.infinite_volume` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 7 | `build.first_error(State, Actor, Scope, Config) == physics_degenerate_chain` | `err:physics.degenerate_chain` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 8 | `build.first_error(State, Actor, Scope, Config) == physics_articulated_missing_collider` | `err:physics.articulated_missing_collider` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 9 | `build.first_error(State, Actor, Scope, Config) == physics_constraint_endpoint_not_found` | `err:physics.constraint_endpoint_not_found` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |
| 10 | `sim.build_unstable(State, Scope, Config)` | `err:sim.unstable_parameters` | `REQ-PHY-011` |
| 11 | `sim.recording_active(State, Actor)` | `err:sim.recording_active` | `REQ-PHY-033` |
| 12 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 13 | `true` | `ok(sim.initialised_state(State, Actor, Scope, Config), sim.initialised_receipt(State, Scope, Config), [])` | `REQ-PHY-033`, `REQ-PHY-011`, `REQ-PHY-036` |

`build.first_error(State, Actor, Scope, Config)` is the first error of the build of sim-state.md section 4 in build order (the order `qry:physics.check` lists), or `none`; the seven rows 3 to 9 are mutually exclusive, so their order among themselves is the build order, not the order of the rows. The outcome replaces any existing session simulation and leaves it `Paused` at step 0.

`scope.asset_exists(State, Asset)` and `scope.scene_exists(State, Scene)` hold when a document of an open project holds that asset or scene. The scope names no project or document, so the derived `asset.exists(State, Document, Asset)` and `scene.exists(State, Document, Scene)` do not apply; the holder is found through the asset locator of each open project (`data-model/project-document.md` section 1.3, `locate` and `locate_scene`; ids are unique within a project, INV-DATA-024). The derived members answer through the open view of a document, the locator through the stored documents of an open project.

Replaces any existing session simulation. Session state is `Paused` at step 0. Build is the function of `sim-state.md` §4.

### cmd:sim.stop — End the sandbox session

- **Satisfies:** REQ-PHY-033
- **Gating:** REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `SimScopeArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_stop`; CLI `eidovra sim stop`. UI: the sandbox panel's "close" action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 3 | `true` | `ok(sim.stopped_state(State, Actor), receipt.done, [])` | `REQ-PHY-033` |

Discards the `SimSession`, its pending inputs and event log. An active recording is discarded without a `SimRecording` (use `sim.record_stop` first).

### cmd:sim.play — Run the simulation in response to ticks

- **Satisfies:** REQ-PHY-033, REQ-PHY-043
- **Gating:** REQ-PHY-033, REQ-PHY-043
- **Effects:** none
- **Limits:** limit.timestamp_ms_max
- **Payload:** `SimPlayArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.job_active`, `err:sim.input_out_of_range` (`now` out of `limit.timestamp_ms_max`)
- **Undo:** None.
- **Surfaces:** MCP tool `sim_play`; CLI `eidovra sim play`. UI: the play button.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 3 | `abs(Now) > limit.timestamp_ms_max` | `err:sim.input_out_of_range` | `REQ-PHY-055` |
| 4 | `true` | `ok(sim.played_state(State, Actor, Now), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-043` |

`sim.played_state` sets the mode `Running` and `TickAccount::tick_accounted` to `now_us * step_rate` with `now_us = Now * 1000` (sandbox-control.md section 1), so the first tick owes zero steps. The tick accounting is the block `sandbox.tick` of sandbox-control.md. The payload's `now` is bounded by `limit.timestamp_ms_max` (`sandbox-control.md` section 1).

Sets mode `Running`, and sets `TickAccount::tick_accounted` to `now_us · step_rate`, with `now_us = now · 1000` from the payload's `now` (`sandbox-control.md` §1), so the first tick owes zero
steps (`sandbox-control.md` §1). While running, the core handles
`Command::App(AppCommand::Tick { now })` by computing `steps_owed` with integer accounting and running exactly that many steps as a
`sim.step` (`sandbox-control.md` §1, ADR-0616). The recorded command is the step count, so replays never read a clock (`determinism.md` §8).
`sim.pause` stops the ticks from stepping; a tick received while paused is ignored and does not move the accounting.

### cmd:sim.pause — Stop ticks from stepping

- **Satisfies:** REQ-PHY-033
- **Gating:** REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `SimScopeArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_pause`; CLI `eidovra sim pause`. UI: the pause button.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 3 | `true` | `ok(sim.paused_state(State, Actor), receipt.done, [])` | `REQ-PHY-033` |

### cmd:sim.step — Advance the simulation

- **Satisfies:** REQ-PHY-011, REQ-PHY-020, REQ-PHY-033, REQ-PHY-043
- **Gating:** REQ-PHY-011, REQ-PHY-020, REQ-PHY-033, REQ-PHY-043, REQ-PHY-045
- **Effects:** eff:Job
- **Limits:** limit.max_steps_per_command, limit.inline_step_limit, limit.max_recording_bytes
- **Payload:** `SimStepArgs { count: u32 }`
- **Result:** `SimReceipt::Stepped { step, events, triggers }` (`triggers` lists, in event order, each `TriggerEntered` event of the steps this command ran as a `TriggerEntry` carrying `owner_object`, the `SceneObject` id of the instance that owns the trigger collider, `None` for a scene collider or a build that is not a scene; ENV emits `evt:scene.trigger_entered` from these entries, `environments/interaction-physics.md` §1.1), or `SimReceipt::JobStarted { job }` when `count > INLINE_STEP_LIMIT` or the simulation exceeds the inline limits (`performance.md` §2)
- **Errors:** `err:sim.not_initialised`, `err:sim.job_active`, `err:sim.input_invalid` (the failing pending input, `details.index`), `err:sim.input_out_of_range`, `err:sim.body_not_found`, `err:sim.body_not_dynamic`, `err:sim.collider_not_kinematic`, `err:sim.nonfinite_state`, `err:sim.limit_exceeded`, `err:sim.step_failed` (`details.step`), `err:sim.recording_corrupt`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_step`; CLI `eidovra sim step --count N`. UI: the step button, and the scrub control of the timeline.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 3 | `Count == 0` | `ok(State, Stepped(sim.step_index(State, Actor), 0, []), [])` | `REQ-PHY-033` |
| 4 | `Count > limit.max_steps_per_command` | `err:sim.limit_exceeded` | `REQ-PHY-033`, `REQ-PHY-043` |
| 5 | `sim.pending_invalid(State, Actor)` | `err:sim.input_invalid` | `REQ-PHY-033` |
| 6 | `sim.pending_out_of_range(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-033` |
| 7 | `sim.pending_body_missing(State, Actor)` | `err:sim.body_not_found` | `REQ-PHY-033` |
| 8 | `sim.pending_body_not_dynamic(State, Actor)` | `err:sim.body_not_dynamic` | `REQ-PHY-033` |
| 9 | `sim.pending_collider_not_kinematic(State, Actor)` | `err:sim.collider_not_kinematic` | `REQ-PHY-033` |
| 10 | `Count > limit.inline_step_limit or sim.over_inline_limits(State, Actor)` | `ok(sim.job_started_state(State, Actor, Count, Requester), JobStarted(sim.step_job_id(Actor, Requester)), [Job(sim.step_request(State, Actor, Count, Requester))])` | `REQ-PHY-011`, `REQ-PHY-043` |
| 11 | `run.first_failure(State, Actor, Count) == Some("sim.nonfinite_state")` | `err:sim.nonfinite_state` | `REQ-PHY-020` |
| 12 | `run.first_failure(State, Actor, Count) == Some("sim.limit_exceeded")` | `err:sim.limit_exceeded` | `REQ-PHY-020` |
| 13 | `run.first_failure(State, Actor, Count) == Some("sim.step_failed")` | `err:sim.step_failed` | `REQ-PHY-020` |
| 14 | `run.first_failure(State, Actor, Count) == Some("sim.recording_corrupt")` | `err:sim.recording_corrupt` | `REQ-PHY-037` |
| 15 | `sim.recorded_bytes(State, Actor, Count) > limit.max_recording_bytes` | `err:sim.limit_exceeded` | `REQ-PHY-037`, `AC-PHY-088.5` |
| 16 | `true` | `ok(sim.stepped_state(State, Actor, Count), Stepped(sim.step_index_after(State, Actor, Count), sim.events_in_run(State, Actor, Count), sim.triggers_in_run(State, Actor, Count)), [])` | `REQ-PHY-011`, `REQ-PHY-020`, `REQ-PHY-033`, `REQ-PHY-043` |

Row 3 is the `count` of 0 no-op (sim-jobs.md section 8 and the algorithm line): no step, no job, no error. It follows `err:sim.job_active` (row 2): an active job refuses a zero-count step as it refuses every other step command. Rows 5 to 9 validate `pending` in order and are refused before any change (`details.index` names the failing pending input for rows 5 and 6). Row 10 is the job path of sim-jobs.md section 1: its new state is the session of `sim-jobs.md` section 3 item 2 (the job slot set, `captured_inputs` the old `pending`, `pending` empty, the recording builder moved into the job; `sim.job_started_state`), and its effect is the `Effect::Job(JobRequest)` of section 3 item 3, `JobRequest { kind: SimRun, input, cache_key, requested_by, show_progress, base }` (`architecture/effects-jobs.md` section 3.1; `SimRun` is a unit variant of `JobKind` and its input is the frame of `encoding.md` row `0x08`), which the earlier shorthand `SimRun(step, hash, count)` stood for (ledger WG-6746, row R16). Rows 4, 12 and 15 are the three uses of `err:sim.limit_exceeded` (sim-state.md section 8: `err:physics.limit_exceeded` is the build-time code, `err:sim.limit_exceeded` the run-time code): `Count` above `MAX_STEPS_PER_COMMAND`, and a limit met while running (events per step, recording bytes). `run.first_failure` is the first failure of `run_steps` (solver.md section 9) over `Count` steps, as `Some` of the text of its code (`None` when the run succeeds), so rows 11 to 14 compare it with `Some("sim.<name>")`; on error the session state and the pending queue are unchanged. `details.step` of `err:sim.step_failed` is the step that failed. The block `sim.step_run` below states the run, the new session and the receipt values; the step function `sim_step` itself is a named hole (`solver.md` section 11).

Algorithm: a `count` of 0 runs no step, starts no job and returns `SimReceipt::Stepped { step, events: 0, triggers: [] }` with no error (when no job is active, row 2). Otherwise validate `pending` in order; run `run_steps` (`solver.md` §9) for `count` steps, applying `pending` at the first step and clearing
it; append events to `event_log`; if recording, append inputs, events and checkpoints (`recording-modes.md` §2.1). On error the session state
and pending queue are unchanged (the caller keeps its state, contracts §4).

**The run, the new session and the receipt of `cmd:sim.step` as definitions (WG-6746).** `sim.run_result(State, Actor, Count)` is `run_steps` (`solver.md` section 9) over `Count` steps from the `SimState` of the actor, with the pending inputs queued at the first step (`inputs_by_step = { state.step: pending }`: "applying `pending` at the first step and clearing it"). `run.first_failure` is its error, as `Some` of the code text, and `None` when it succeeded. `sim.stepped_state(State, Actor, Count)` is the state with the session of the actor replaced by `sim.stepped_session`: the state of the run, `pending` empty, the events appended to `event_log` as `TimedEvent { step, event }` with the `step` the event carries, and the recording builder, when there is one, extended by the run (`recording-modes.md` section 2.1: inputs with their step, events, checkpoints; `sim.recording_extended` below, which uses the state hash of `encoding.md` section 6). When the run failed, the state is `State` itself (the session and the pending queue are unchanged). The receipt values are the step reached, `Count` more than the step before (the output satisfies `output.state.step = start.step + steps`, `sim-jobs.md` section 5); the number of events of the run; and the `TriggerEntered` events of the run as `TriggerEntry` values, in event order, whose `owner_object` is the object of the trigger collider in the table that "lives in the session beside `SimState`" (`sim-state.md` section 4.4 item 4): `SimSession` has no field for that table, so `sim.collider_object` is a named hole (ledger WG-6746, question 5). `sim.job_started_state` is the session of `sim-jobs.md` section 3 item 2 for row 10: the session itself with `job = Some(SimJob { job, Step, start_hash, steps: Count, captured_inputs: pending, recording })`, `pending` empty and the recording builder moved into the job (`recording` is then `None`), the state unchanged. The job id, the state hash and the `JobRequest` are the definitions `sim.step_job_id`, `sim.session_hash` and `sim.step_request` below (ledger WG-6746, question 4; WG-6764): the id is `derive_job_id` of the effect (`effects-jobs.md` section 3.1, block `job.id`), the input bytes are the canonical encoding of `encoding.md` row `0x08` (`enc.step_job_input`) wrapped as `Inline` or `ByHash` by `job.input_of` (block `job.input`), and the cache key is `memo_key` of `JobOutput(SimRun)` and that input (`incremental-computation.md` section 1.1, block `memo.key`).

**The job id, the input, the cache key and the recording append of `cmd:sim.step` as definitions (WG-6764).** `sim.step_job_id(Actor, Requester)` is `job.derive_id` of `EffectId { actor: Actor, command: Requester, index: 0 }`: the `Job` is the only effect of row 10, so its position in the list is 0, and `Requester` is the id of the command (ADR-1164 item 1; ledger WG-6764, question Q-A2 for a command inside a transaction). `sim.step_input` is `job.input_of` of the frame `0x08` built by `enc.step_job_input` from the hash of the state, `Count`, the pending inputs and the recording builder of the session before the start (the fields `SimJob` moves into the job). `sim.step_cache_key` is `memo.key(JobOutput(SimRun()), input)`, which is `JobRequest.cache_key` by its definition (`effects-jobs.md` section 3.1). `sim.recording_extended(S, Out, Events, B)` is the append of `recording-modes.md` section 2.1 and section 3.1 for the run from the session `S` (before the step) to the state `Out`: the inputs of `pending(S)` with the step they were applied at, which is `step(state(S))` (`sim.first_step_inputs`); the events with their step (`sim.timed`); a checkpoint for every step `s` after the start, up to and including the step reached, with `s` a multiple of 120 (`CHECKPOINT_INTERVAL`), whose hash is `enc.state_hash` of the state after `s - step(state(S))` steps (`sim.state_after`: `run_steps` over that many steps from the session state, which is the state the longer run passes through, since `run_steps` is `sim_step` applied step after step; the `Err` arm of that definition is `unreachable("sim.state_after.run-failed")`, a named failure that is not reached for a run that succeeded); when the builder records frames, one frame per step of the run, frame `k` being the state after `k` steps (`recording-modes.md` section 3.1): the particle positions, the rigid poses (`position` and `orientation` of each rigid body) and, per field, the displacement `d` of that field (`recording-modes.md` section 3: "cell displacement per frame", empty for water because `FieldState.d` is empty for water); and `end_step` is the step reached. The checkpoint at `end_step` is written by `sim.record_stop`, and the checkpoint at `initial.step` by `sim.record_start` (below), not by the append (ADR-1170, question Q-R1). Row 15 is the size check (question Q-R2): after the run, `sim.recorded_bytes` is the encoded size of the `frames`, `inputs` and `events` of the extended builder, which are the three parts `MAX_RECORDING_BYTES` counts (`recording-modes.md` section 2.1), and a size strictly above `limit.max_recording_bytes` is `err:sim.limit_exceeded` with the state and the pending queue unchanged (a run without a recording has size 0).

```noema sim.step_run
def sim.steps_of :: int -> u64.
sim.steps_of(X) := X.

def sim.no_input_map :: map(u64, array(sim_input)).
sim.no_input_map := map.empty().

def sim.first_step_inputs :: app_state -> actor_id -> map(u64, array(sim_input)).
sim.first_step_inputs(State, Actor) :=
    map.insert(sim.no_input_map, step(sim.sim_state_of(State, Actor)), sim.pending_of(State, Actor)).

def sim.run_result :: app_state -> actor_id -> u32 -> result(pair(sim_state, array(sim_event)), str).
sim.run_result(State, Actor, Count) :=
    case(sim_session.lookup(State, Actor),
         [ None() => Err("sim.not_initialised")
         , Some(S) => solver.run_steps(bodies(S), constraint_keys(S), state(S), sim.steps_of(Count), map.insert(sim.no_input_map, step(state(S)), pending(S))) ]).

def run.first_failure :: app_state -> actor_id -> u32 -> option(str).
run.first_failure(State, Actor, Count) :=
    case(sim.run_result(State, Actor, Count), [ Err(E) => Some(E), Ok(_) => None() ]).

def sim.event_step :: sim_event -> u64.
sim.event_step(E) :=
    case(E, [ ConstraintBroken(_, N, _) => N, Contact(_, _, N, _, _) => N, TriggerEntered(_, _, N) => N, TriggerLeft(_, _, N) => N ]).

def sim.timed :: sim_event -> timed_event.
sim.timed(E) := TimedEvent(sim.event_step(E), E).

def sim.recording_extended :: sim_session -> sim_state -> array(sim_event) -> recording_builder -> recording_builder.
sim.recording_extended(S, Out, Events, B) :=
    RecordingBuilder(scope(B), run(B), bodies(B), config(B), initial(B), initial_hash(B),
                     array.concat(inputs(B), sim.new_inputs(S)),
                     array.concat(checkpoints(B), sim.new_checkpoints(S, Out)),
                     array.concat(events(B), array.map(sim.timed, Events)),
                     sim.frames_extended(S, Out, frames(B)),
                     step(Out)).

def sim.new_inputs :: sim_session -> array(timed_input).
sim.new_inputs(S) := array.map(sim.timed_input_at(step(state(S))), pending(S)).

def sim.recorded_bytes :: app_state -> actor_id -> u32 -> int.
sim.recorded_bytes(State, Actor, Count) :=
    case(sim_session.lookup(State, Actor),
         [ None() => 0
         , Some(S) => case(sim.run_result(State, Actor, Count),
                           [ Err(_) => 0,
                             Ok(R) => sim.recording_bytes(sim.recording_after(S, fst(R), snd(R))) ]) ]).

def sim.recording_bytes :: option(recording_builder) -> int.
sim.recording_bytes(O) :=
    case(O, [ None() => 0,
              Some(B) => array.len(enc.opt_position_frames(frames(B))) + array.len(enc.vec_timed_input(inputs(B))) + array.len(enc.vec_timed_event(events(B))) ]).

def sim.timed_input_at :: u64 -> sim_input -> timed_input.
sim.timed_input_at(Step, I) := TimedInput(Step, I).

def sim.run_offsets :: sim_session -> sim_state -> array(int).
sim.run_offsets(S, Out) := array.tabulate(step(Out) - step(state(S)), I, I + 1).

def sim.state_after :: sim_session -> int -> sim_state.
sim.state_after(S, K) :=
    case(solver.run_steps(bodies(S), constraint_keys(S), state(S), K, map.insert(sim.no_input_map, step(state(S)), pending(S))),
         [ Ok(P) => fst(P), Err(_) => state(S) ]).

def sim.checkpoint_due :: sim_session -> int -> bool.
sim.checkpoint_due(S, K) := ((step(state(S)) + K) rem 120) == 0.

def sim.checkpoint_at :: sim_session -> int -> checkpoint.
sim.checkpoint_at(S, K) := Checkpoint(step(state(S)) + K, enc.state_hash(sim.state_after(S, K))).

def sim.new_checkpoints :: sim_session -> sim_state -> array(checkpoint).
sim.new_checkpoints(S, Out) := array.map(sim.checkpoint_at(S), array.filter(sim.checkpoint_due(S), sim.run_offsets(S, Out))).

def sim.no_v3s :: array(v3).
sim.no_v3s := array.empty().

def sim.no_poses :: array(rigid_pose).
sim.no_poses := array.empty().

def sim.no_vec2s :: array(vec2).
sim.no_vec2s := array.empty().

def sim.particle_position :: particle_state -> v3.
sim.particle_position(P) := position(P).

def sim.rigid_pose_of :: rigid_state -> rigid_pose.
sim.rigid_pose_of(R) := RigidPose(position(R), orientation(R)).

def sim.add_positions :: sim_session -> array(v3) -> int -> array(v3).
sim.add_positions(S, Acc, K) := array.concat(Acc, array.map(sim.particle_position, particles(sim.state_after(S, K)))).

def sim.add_poses :: sim_session -> array(rigid_pose) -> int -> array(rigid_pose).
sim.add_poses(S, Acc, K) := array.concat(Acc, array.map(sim.rigid_pose_of, rigids(sim.state_after(S, K)))).

def sim.add_field_cells :: sim_session -> int -> array(vec2) -> int -> array(vec2).
sim.add_field_cells(S, I, Acc, K) := array.concat(Acc, d(array.at(fields(sim.state_after(S, K)), I))).

def sim.field_cells :: sim_session -> sim_state -> position_frames -> int -> array(vec2).
sim.field_cells(S, Out, F, I) := array.concat(array.at(fields(F), I), array.fold(sim.add_field_cells(S, I), sim.no_vec2s, sim.run_offsets(S, Out))).

def sim.position_frames_extended :: sim_session -> sim_state -> position_frames -> position_frames.
sim.position_frames_extended(S, Out, F) :=
    PositionFrames(stride(F), particle_count(F),
                   array.concat(positions(F), array.fold(sim.add_positions(S), sim.no_v3s, sim.run_offsets(S, Out))),
                   rigid_count(F),
                   array.concat(rigid_poses(F), array.fold(sim.add_poses(S), sim.no_poses, sim.run_offsets(S, Out))),
                   array.tabulate(array.len(fields(F)), I, sim.field_cells(S, Out, F, I))).

def sim.frames_extended :: sim_session -> sim_state -> option(position_frames) -> option(position_frames).
sim.frames_extended(S, Out, O) := case(O, [ None() => None(), Some(F) => Some(sim.position_frames_extended(S, Out, F)) ]).

def sim.recording_after :: sim_session -> sim_state -> array(sim_event) -> option(recording_builder).
sim.recording_after(S, Out, Events) :=
    case(recording(S), [ None() => None(), Some(B) => Some(sim.recording_extended(S, Out, Events, B)) ]).

def sim.stepped_session :: sim_session -> sim_state -> array(sim_event) -> sim_session.
sim.stepped_session(S, Out, Events) :=
    SimSession(scope(S), mode(S), Out, bodies(S), constraint_keys(S), sim.no_pending, sim.recording_after(S, Out, Events),
               array.concat(event_log(S), array.map(sim.timed, Events)), job(S)).

def sim.no_pending :: array(sim_input).
sim.no_pending := array.empty().

def sim.with_session_of :: app_state -> actor_id -> sim_session -> app_state.
sim.with_session_of(State, Actor, S) :=
    app_state.with_session(State, session_state.with_sim(session(State), map.insert(sim(session(State)), Actor, S))).

def sim.stepped_state :: app_state -> actor_id -> u32 -> app_state.
sim.stepped_state(State, Actor, Count) :=
    case(sim_session.lookup(State, Actor),
         [ None() => State
         , Some(S) => case(sim.run_result(State, Actor, Count),
                           [ Err(_) => State,
                             Ok(R) => sim.with_session_of(State, Actor, sim.stepped_session(S, fst(R), snd(R))) ]) ]).

def sim.run_events :: app_state -> actor_id -> u32 -> array(sim_event).
sim.run_events(State, Actor, Count) :=
    case(sim.run_result(State, Actor, Count), [ Err(_) => solver.no_events, Ok(R) => snd(R) ]).

def sim.step_index_after :: app_state -> actor_id -> u32 -> u64.
sim.step_index_after(State, Actor, Count) := sim.step_index(State, Actor) + sim.steps_of(Count).

def sim.events_in_run :: app_state -> actor_id -> u32 -> u32.
sim.events_in_run(State, Actor, Count) := array.len(sim.run_events(State, Actor, Count)).

def sim.no_triggers :: array(trigger_entry).
sim.no_triggers := array.empty().

def sim.add_trigger :: sim_session -> array(trigger_entry) -> sim_event -> array(trigger_entry).
sim.add_trigger(S, Acc, E) :=
    case(E, [ TriggerEntered(C, B, N) => array.push(Acc, TriggerEntry(N, C, B, sim.collider_object(S, C))),
              ConstraintBroken(_, _, _) => Acc, Contact(_, _, _, _, _) => Acc, TriggerLeft(_, _, _) => Acc ]).

def sim.triggers_in_run :: app_state -> actor_id -> u32 -> array(trigger_entry).
sim.triggers_in_run(State, Actor, Count) :=
    array.fold(sim.add_trigger(map.get(sim(session(State)), Actor)), sim.no_triggers, sim.run_events(State, Actor, Count)).

def sim.step_effect :: actor_id -> command_id -> effect_id.
sim.step_effect(Actor, Requester) := EffectId(Actor, Requester, 0).

def sim.step_job_id :: actor_id -> command_id -> id(job).
sim.step_job_id(Actor, Requester) := job.derive_id(sim.step_effect(Actor, Requester)).

def sim.session_hash :: app_state -> actor_id -> content_hash.
sim.session_hash(State, Actor) := enc.state_hash(sim.sim_state_of(State, Actor)).

def sim.step_request :: app_state -> actor_id -> u32 -> command_id -> job_request.
sim.step_request(State, Actor, Count, Requester) :=
    JobRequest(SimRun(), sim.step_input(State, Actor, Count), sim.step_cache_key(State, Actor, Count), Requester, true, None()).

def sim.step_bytes :: app_state -> actor_id -> u32 -> array(u8).
sim.step_bytes(State, Actor, Count) :=
    case(sim_session.lookup(State, Actor),
         [ None() => array.empty()
         , Some(S) => enc.step_job_input(sim.session_hash(State, Actor), sim.steps_of(Count), pending(S), recording(S)) ]).

def sim.step_input :: app_state -> actor_id -> u32 -> job_input.
sim.step_input(State, Actor, Count) := job.input_of(sim.step_bytes(State, Actor, Count)).

def sim.step_cache_key :: app_state -> actor_id -> u32 -> content_hash.
sim.step_cache_key(State, Actor, Count) := memo.key(JobOutput(SimRun()), sim.step_input(State, Actor, Count)).

def sim.replay_job_id :: actor_id -> command_id -> id(job).
sim.replay_job_id(Actor, Requester) := job.derive_id(sim.step_effect(Actor, Requester)).

def sim.replay_request :: content_hash -> command_id -> job_request.
sim.replay_request(Recording, Requester) :=
    JobRequest(SimRun(), job.input_of(enc.replay_job_input(Recording)),
               memo.key(JobOutput(SimRun()), job.input_of(enc.replay_job_input(Recording))), Requester, true, None()).

def sim.bake_job_id :: actor_id -> command_id -> id(job).
sim.bake_job_id(Actor, Requester) := job.derive_id(sim.step_effect(Actor, Requester)).

def sim.bake_request :: content_hash -> bake_selection -> command_id -> job_request.
sim.bake_request(Recording, Selection, Requester) :=
    JobRequest(SimRun(), job.input_of(enc.bake_job_input(Recording, Selection)),
               memo.key(JobOutput(SimRun()), job.input_of(enc.bake_job_input(Recording, Selection))), Requester, true, None()).

def sim.step_receipt :: app_state -> effect_id -> job_result -> command_receipt.

def sim.body_ref_of :: app_state -> actor_id -> body_id -> body_ref.

def sim.job_started_session :: app_state -> actor_id -> u32 -> command_id -> option(sim_session).
sim.job_started_session(State, Actor, Count, Requester) :=
    case(sim_session.lookup(State, Actor),
         [ None() => None()
         , Some(S) => Some(SimSession(scope(S), mode(S), state(S), bodies(S), constraint_keys(S), sim.no_pending, None(),
               event_log(S),
               Some(SimJob(sim.step_job_id(Actor, Requester), Step(), sim.session_hash(State, Actor), sim.steps_of(Count), pending(S), recording(S), false)))) ]).

def sim.job_started_state :: app_state -> actor_id -> u32 -> command_id -> app_state.
sim.job_started_state(State, Actor, Count, Requester) :=
    case(sim.job_started_session(State, Actor, Count, Requester), [ None() => State, Some(S) => sim.with_session_of(State, Actor, S) ]).
```

**Worked example of the `Step` job input and key (WG-6764).** A `Step` input whose start hash is 32 bytes of `11`, with `steps = 3`, the one captured input `ReleaseForces` (discriminant `07`) and no recording. The frame is the row `0x08` of `encoding.md` (tag `08`, version `0100`, payload length 50 as `32000000`), and the job input is `Inline` of those 57 bytes, which are far below `JOB_INPUT_INLINE_MAX`. The bytes and the key were worked out by the independent Python encoder `tools/eidovra-spec/worked_bytes.py`, not by the blocks, and `translate.py selftest` recomputes them and compares them with this table.

| Value | Hexadecimal |
|---|---|
| `enc.step_job_input` (57 bytes) | `080100320000001111111111111111111111111111111111111111111111111111111111111111030000000000000001000000000000000700` |
| `memo_key(JobOutput(SimRun), Inline(frame))` | `fef55b90da23be2446d55f397d97b9af9d9f489f50d3bb4a0b340e4fed27977c` |

### cmd:sim.reset — Rebuild the simulation at step 0

- **Satisfies:** REQ-PHY-033, REQ-PHY-042
- **Gating:** REQ-PHY-033, REQ-PHY-042
- **Effects:** none
- **Limits:** none
- **Payload:** `SimScopeArgs`
- **Result:** `SimReceipt::Initialised { bodies, particles, constraints, colliders }`
- **Errors:** `err:sim.not_initialised`, plus the build errors of `sim.init` (`err:physics.invalid_parameter`, `err:physics.limit_exceeded`, `err:physics.degenerate_inertia`, `err:physics.infinite_volume`, `err:physics.degenerate_chain`, `err:physics.articulated_missing_collider`, `err:physics.constraint_endpoint_not_found`), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_reset`; CLI `eidovra sim reset`. UI: the reset button.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_invalid_parameter` | `err:physics.invalid_parameter` | `REQ-PHY-033`, `REQ-PHY-042` |
| 3 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_limit_exceeded` | `err:physics.limit_exceeded` | `REQ-PHY-033`, `REQ-PHY-042` |
| 4 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_degenerate_inertia` | `err:physics.degenerate_inertia` | `REQ-PHY-033`, `REQ-PHY-042` |
| 5 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_infinite_volume` | `err:physics.infinite_volume` | `REQ-PHY-033`, `REQ-PHY-042` |
| 6 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_degenerate_chain` | `err:physics.degenerate_chain` | `REQ-PHY-033`, `REQ-PHY-042` |
| 7 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_articulated_missing_collider` | `err:physics.articulated_missing_collider` | `REQ-PHY-033`, `REQ-PHY-042` |
| 8 | `build.first_error(State, Actor, sim.scope(State, Actor), sim.config(State, Actor)) == physics_constraint_endpoint_not_found` | `err:physics.constraint_endpoint_not_found` | `REQ-PHY-033`, `REQ-PHY-042` |
| 9 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 10 | `true` | `ok(sim.reset_state(State, Actor), sim.initialised_receipt(State, sim.scope(State, Actor), sim.config(State, Actor)), [])` | `REQ-PHY-033`, `REQ-PHY-042` |

Rebuilds from the authored data with the session's `SimConfig`, clears `pending`, `event_log`, field state and every broken constraint,
ends an active recording (its builder is discarded), and sets mode `Paused`. Breaking is reversible only by this command.

### cmd:sim.set_config — Change time base or solver settings

- **Satisfies:** REQ-PHY-017, REQ-PHY-011, REQ-PHY-033
- **Gating:** REQ-PHY-017, REQ-PHY-011, REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `SimSetConfigArgs`
- **Result:** `SimReceipt::Initialised { bodies, particles, constraints, colliders }`
- **Errors:** `err:sim.not_initialised`, `err:sim.recording_active`, `err:physics.invalid_parameter`, `err:sim.unstable_parameters`, plus the build errors of `sim.init` (`err:physics.limit_exceeded`, `err:physics.degenerate_inertia`, `err:physics.infinite_volume`, `err:physics.degenerate_chain`, `err:physics.articulated_missing_collider`, `err:physics.constraint_endpoint_not_found`), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_set_config`; CLI `eidovra sim config`. UI: the solver settings section of the sandbox panel.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.recording_active(State, Actor)` | `err:sim.recording_active` | `REQ-PHY-033` |
| 3 | `config.invalid_parameter(Config)` | `err:physics.invalid_parameter` | `REQ-PHY-017` |
| 4 | `config.unstable(State, Actor, Config)` | `err:sim.unstable_parameters` | `REQ-PHY-011`, `REQ-PHY-017` |
| 5 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_limit_exceeded` | `err:physics.limit_exceeded` | `REQ-PHY-033`, `REQ-PHY-011` |
| 6 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_degenerate_inertia` | `err:physics.degenerate_inertia` | `REQ-PHY-033`, `REQ-PHY-011` |
| 7 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_infinite_volume` | `err:physics.infinite_volume` | `REQ-PHY-033`, `REQ-PHY-011` |
| 8 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_degenerate_chain` | `err:physics.degenerate_chain` | `REQ-PHY-033`, `REQ-PHY-011` |
| 9 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_articulated_missing_collider` | `err:physics.articulated_missing_collider` | `REQ-PHY-033`, `REQ-PHY-011` |
| 10 | `build.first_error(State, Actor, sim.scope(State, Actor), Config) == physics_constraint_endpoint_not_found` | `err:physics.constraint_endpoint_not_found` | `REQ-PHY-033`, `REQ-PHY-011` |
| 11 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 12 | `true` | `ok(sim.config_state(State, Actor, Config), sim.initialised_receipt(State, sim.scope(State, Actor), Config), [])` | `REQ-PHY-017`, `REQ-PHY-011`, `REQ-PHY-033` |

`sim.config_state` rebuilds the simulation at step 0 when `step_rate`, `substeps`, `solver_iterations`, `max_speed` or `self_collide_joints` change; a change of only `force_fields` is the outcome of `cmd:sim.set_force_fields`; when the field count or a field dimension changes, the field state is rebuilt with zero state (sim-state.md section 4.2 step 8), otherwise it is kept and the new parameters apply from the next step. The text gives no row for the case in which the config is unchanged.

Any change to `step_rate`, `substeps`, `solver_iterations`, `max_speed` or `self_collide_joints` rebuilds the simulation at step 0. A change of only
`force_fields` is equivalent to `sim.set_force_fields`. A change of `displacement_fields` is the only way to change them: it is not a
`SimInput`, and it has no separate command. When the field count or any field dimension changes, the fields' state is rebuilt with zero
state (`sim-state.md` §4.2 step 8); otherwise the field state is kept and the new parameters apply from the next step.

### cmd:sim.apply_force — Apply a constant force for a number of steps

- **Satisfies:** REQ-PHY-033, REQ-PHY-032
- **Gating:** REQ-PHY-033, REQ-PHY-032
- **Effects:** none
- **Limits:** limit.max_applied_steps
- **Generator:** gen.ApplyForce
- **Payload:** `ApplyForceArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.body_not_found`, `err:sim.body_not_dynamic`, `err:sim.input_out_of_range` (`steps` out of `1..=MAX_APPLIED_STEPS`, or `at_step` not the next step), `err:sim.input_invalid` (non-finite force), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_apply_force`; CLI `eidovra sim apply-force`. UI: the force gizmo of the viewport in the sandbox.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.body_exists(State, Actor, Body)` | `err:sim.body_not_found` | `REQ-PHY-033` |
| 3 | `\+ sim.body_dynamic(State, Actor, Body)` | `err:sim.body_not_dynamic` | `REQ-PHY-033` |
| 4 | `Steps < 1 or Steps > limit.max_applied_steps or AtStep \== sim.next_step(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-032` |
| 5 | `(\+ v3.finite(Force)) or sim.force_over_bound(sim.sim_state_of(State, Actor), sim.body_table(State, Actor), sim.body_ref_of(State, Actor, Body), Force)` | `err:sim.input_invalid` | `REQ-PHY-032` |
| 6 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 7 | `true` | `ok(sim.input_queued_state(State, Actor, AtStep, ApplyForce(sim.body_ref(State, Actor, Body), Force, Steps)), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-032` |

`limit.max_force_acceleration` multiplied by the mass is `MAX_FORCE_ACCELERATION * mass` (sim-state.md section 8, `1.0e4` m/s2, an `f64` value): a force above it is `err:sim.input_invalid` when the command is accepted, so an accepted command never fails at its step. The row compares the length `sqrt(F · F)` of the force with the product `MAX_FORCE_ACCELERATION · mass`: the product is one `f64` multiplication of the float rule, and the comparison is the IEEE comparison of the two values.
```noema gen.ApplyForce
def gen.force_component :: u64 -> u64 -> f64 -> u64 -> f64.
gen.force_component(Seed, Case, Mass, K) :=
    f64.from_int(rand.range(seed.derive(Seed, "component", K), Case, 0, 2000)) * (Mass / 1000.0) - Mass.

def gen.ApplyForce :: u64 -> u64 -> body_id -> u64 -> f64 -> apply_force_args.
gen.ApplyForce(Seed, Case, Body, NextStep, Mass) :=
    ApplyForceArgs(Body,
        Vec3(gen.force_component(Seed, Case, Mass, 0),
             gen.force_component(Seed, Case, Mass, 1),
             gen.force_component(Seed, Case, Mass, 2)),
        rand.range(seed.derive(Seed, "steps"), Case, 1, limit.max_applied_steps),
        NextStep).
```

The generator draws a force whose components lie in `[-Mass, Mass]` newtons (each component is a multiple of `Mass / 1000.0` shifted by `Mass`, drawn from the indexed sub-seed `seed.derive(Seed, "component", K)` of `traceability/mechanical-forms.md` section 7; the length is below `limit.max_force_acceleration * Mass`, so the command is accepted), `steps` in `1..=limit.max_applied_steps`, and `at_step` equal to the next step. The refusal cases of AC-PHY-056.1 (`at_step` one less than the next step) and of the step range are tables of explicit values. All draws are non-negative integers, as `rand.range` of `traceability/mechanical-forms.md` section 7 requires; the sign is applied by the subtraction. `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2.

Appends `SimInput::ApplyForce`. The force acts for `steps` steps from the next step; a force greater than `MAX_FORCE_ACCELERATION · mass` is
`err:sim.input_invalid` when the command is accepted, so an accepted command never fails at its step.

### cmd:sim.apply_impulse — Apply an instantaneous impulse

- **Satisfies:** REQ-PHY-033, REQ-PHY-032
- **Gating:** REQ-PHY-033, REQ-PHY-032
- **Effects:** none
- **Limits:** none
- **Payload:** `ApplyImpulseArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.body_not_found`, `err:sim.body_not_dynamic`, `err:sim.input_out_of_range` (`at_step` not the next step), `err:sim.input_invalid` (non-finite impulse), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_apply_impulse`; CLI `eidovra sim apply-impulse`. UI: the impulse tool (click-and-flick in the viewport).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.body_exists(State, Actor, Body)` | `err:sim.body_not_found` | `REQ-PHY-033` |
| 3 | `\+ sim.body_dynamic(State, Actor, Body)` | `err:sim.body_not_dynamic` | `REQ-PHY-033` |
| 4 | `AtStep \== sim.next_step(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-032` |
| 5 | `(\+ v3.finite(Impulse)) or (option.is_some(At) and \+ v3.finite(option.get(At)))` | `err:sim.input_invalid` | `REQ-PHY-032` |
| 6 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 7 | `true` | `ok(sim.input_queued_state(State, Actor, AtStep, ApplyImpulse(sim.body_ref(State, Actor, Body), Impulse, At)), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-032` |

### cmd:sim.move_collider — Set a kinematic collider's transform

- **Satisfies:** REQ-PHY-033, REQ-PHY-028, REQ-PHY-068
- **Gating:** REQ-PHY-033, REQ-PHY-028, REQ-PHY-068
- **Effects:** none
- **Limits:** none
- **Payload:** `MoveColliderArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.collider_not_found` (the `ColliderId` is not in the build table; `details.collider`), `err:sim.input_out_of_range` (`at_step` not the next step), `err:sim.collider_not_kinematic`, `err:sim.input_invalid` (non-finite transform), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_move_collider`; CLI `eidovra sim move-collider`. UI: the collider gizmo drags a kinematic collider.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.collider_exists(State, Actor, Collider)` | `err:sim.collider_not_found` | `REQ-PHY-068` |
| 3 | `AtStep \== sim.next_step(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-033` |
| 4 | `\+ sim.collider_kinematic(sim.sim_state_of(State, Actor), sim.body_table(State, Actor), map.get(collider_ids(sim.sim_state_of(State, Actor)), Collider))` | `err:sim.collider_not_kinematic` | `REQ-PHY-028` |
| 5 | `\+ transform.finite(Transform)` | `err:sim.input_invalid` | `REQ-PHY-033` |
| 6 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 7 | `true` | `ok(sim.input_queued_state(State, Actor, AtStep, SetColliderTarget(sim.collider_index(State, Actor, Collider), Transform)), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-028`, `REQ-PHY-068` |

The collider is named by its stable `ColliderId` (`sandbox-control.md` §2), resolved against the build table at the command, so a
move issued before a `sim.reset` cannot retarget another collider. The command appends `SimInput::SetColliderTarget` with the resolved
index, and the recorded input keeps that index (a recording has one build). The collider's owner body must be `Kinematic`; `transform`
is then the world transform the addressed collider takes, and the body pose is set so that it does (`sim-state.md` §4.2 step 4). The other
colliders of the body follow the body.

Interaction rule (ADR-0995, `frontend/viewport/manipulation.md` §3.4): a collider move is a preview. The collider gizmo shows the
pending transform, and on release the viewport issues exactly one `sim.move_collider` with the final transform. A cancelled move issues no
command. The command is not streamed per pointer sample; the body drag `sim.drag_attachment` is the only streamed sandbox input (ADR-0977).

### cmd:sim.drag_attachment — Move an Anchor target

- **Satisfies:** REQ-PHY-033, REQ-PHY-031, REQ-PHY-056
- **Gating:** REQ-PHY-033, REQ-PHY-031, REQ-PHY-056
- **Effects:** none
- **Limits:** none
- **Payload:** `DragAttachmentArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.anchor_not_found`, `err:sim.input_out_of_range` (`at_step` not the next step), `err:sim.input_invalid` (non-finite position), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_drag_attachment`; CLI `eidovra sim drag-attachment`. UI: the attachment handle of the viewport.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.anchor_exists(State, Actor, Anchor)` | `err:sim.anchor_not_found` | `REQ-PHY-031` |
| 3 | `AtStep \== sim.next_step(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-033` |
| 4 | `\+ v3.finite(Position)` | `err:sim.input_invalid` | `REQ-PHY-056` |
| 5 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 6 | `true` | `ok(sim.input_queued_state(State, Actor, AtStep, SetAnchorTarget(sim.anchor_index(State, Actor, Anchor), Position)), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-031`, `REQ-PHY-056` |

### cmd:sim.drag_release — Return an Anchor target to its rest position

- **Satisfies:** REQ-PHY-033, REQ-PHY-056
- **Gating:** REQ-PHY-033, REQ-PHY-056
- **Effects:** none
- **Limits:** none
- **Payload:** `DragReleaseArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.anchor_not_found`, `err:sim.input_out_of_range` (`at_step` not the next step), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_drag_release`; CLI `eidovra sim drag-release`. UI: releasing the attachment handle of the viewport (ManipulationTarget release in `frontend/workspaces/physics-experimentation.md` §7.4).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.anchor_exists(State, Actor, Anchor)` | `err:sim.anchor_not_found` | `REQ-PHY-056` |
| 3 | `AtStep \== sim.next_step(State, Actor)` | `err:sim.input_out_of_range` | `REQ-PHY-033` |
| 4 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 5 | `true` | `ok(sim.input_queued_state(State, Actor, AtStep, ReleaseAnchor(sim.anchor_index(State, Actor, Anchor))), receipt.done, [])` | `REQ-PHY-033`, `REQ-PHY-056` |

Appends `SimInput::ReleaseAnchor` (`sandbox-control.md` §4). The target is set to `anchor_rest` at the step; no other state changes.

### cmd:sim.set_driver — Set a driven root's position

- **Satisfies:** REQ-PHY-027, REQ-PHY-030, REQ-PHY-033
- **Gating:** REQ-PHY-027, REQ-PHY-030, REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `SetDriverArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.body_not_found`, `err:sim.body_not_driven`, `err:sim.input_invalid` (non-finite position), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_set_driver`; CLI `eidovra sim set-driver`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.body_exists(State, Actor, Body)` | `err:sim.body_not_found` | `REQ-PHY-027` |
| 3 | `\+ sim.body_driven(State, Actor, Body)` | `err:sim.body_not_driven` | `REQ-PHY-030` |
| 4 | `\+ v3.finite(Position)` | `err:sim.input_invalid` | `REQ-PHY-027` |
| 5 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 6 | `true` | `ok(sim.input_queued_state(State, Actor, sim.next_step(State, Actor), SetDriverTarget(sim.body_ref(State, Actor, Body), Position)), receipt.done, [])` | `REQ-PHY-027`, `REQ-PHY-030`, `REQ-PHY-033` |

### cmd:sim.set_force_fields — Replace the force fields

- **Satisfies:** REQ-PHY-023, REQ-PHY-022, REQ-PHY-033
- **Gating:** REQ-PHY-023, REQ-PHY-022, REQ-PHY-033
- **Effects:** none
- **Limits:** limit.max_force_fields
- **Payload:** `SetForceFieldsArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:physics.invalid_parameter`, `err:physics.limit_exceeded`, `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_set_force_fields`; CLI `eidovra sim wind` (for `Wind` fields) and `eidovra sim set-force-fields`. UI: the wind and gravity controls.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `force_fields.invalid(Fields)` | `err:physics.invalid_parameter` | `REQ-PHY-023` |
| 3 | `array.len(Fields) > limit.max_force_fields` | `err:physics.limit_exceeded` | `REQ-PHY-022` |
| 4 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 5 | `true` | `ok(sim.force_fields_state(State, Actor, Fields), receipt.done, [])` | `REQ-PHY-023`, `REQ-PHY-022`, `REQ-PHY-033` |

### cmd:sim.poke_water — Add height to a water cell

- **Satisfies:** REQ-PHY-025, REQ-PHY-033
- **Gating:** REQ-PHY-025, REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `PokeWaterArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.field_not_found`, `err:sim.field_cell_out_of_range`, `err:sim.input_invalid` (non-finite amount), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_poke_water`; CLI `eidovra sim poke-water`. UI: the water tool (click on the water).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.field_exists(State, Actor, Field)` | `err:sim.field_not_found` | `REQ-PHY-025` |
| 3 | `\+ sim.cell_in_field(State, Actor, Field, Cell)` | `err:sim.field_cell_out_of_range` | `REQ-PHY-025` |
| 4 | `\+ f64.finite(Amount)` | `err:sim.input_invalid` | `REQ-PHY-025` |
| 5 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 6 | `true` | `ok(sim.input_queued_state(State, Actor, sim.next_step(State, Actor), PokeWater(Field, Cell, Amount)), receipt.done, [])` | `REQ-PHY-025`, `REQ-PHY-033` |

### cmd:sim.release_forces — Remove applied forces

- **Satisfies:** REQ-PHY-033
- **Gating:** REQ-PHY-033
- **Effects:** none
- **Limits:** none
- **Payload:** `SimScopeArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_release_forces`; CLI `eidovra sim release-forces`. UI: the release button of the force gizmo.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 3 | `true` | `ok(sim.forces_released_state(State, Actor), receipt.done, [])` | `REQ-PHY-033` |

`sim.forces_released_state` removes every `AppliedForce` and nothing else; `SimState::anchor_targets` and `SimState::anchor_rest` are unchanged.

`sim.release_forces` removes every `AppliedForce` and nothing else: it does not change `SimState::anchor_targets` or
`SimState::anchor_rest`, so an attachment made by `sim.drag_attachment` stays in place. The only command that returns one anchor
target to its rest position is `sim.drag_release { anchor }` (above; `sandbox-control.md` §4, `SimInput::ReleaseAnchor`).

### cmd:sim.record_start — Start a recording

- **Satisfies:** REQ-PHY-037, REQ-PHY-036
- **Gating:** REQ-PHY-037, REQ-PHY-036
- **Effects:** none
- **Limits:** limit.max_recording_bytes
- **Payload:** `RecordStartArgs`
- **Result:** `CommandReceipt::Done`
- **Errors:** `err:sim.not_initialised`, `err:sim.recording_active`, `err:sim.limit_exceeded` (`details.limit = MAX_RECORDING_BYTES`, when the first frame alone would exceed it), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_record_start`; CLI `eidovra sim record start`. UI: the record button.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `sim.recording_active(State, Actor)` | `err:sim.recording_active` | `REQ-PHY-037` |
| 3 | `recording.first_frame_bytes(State, Actor, Frames) > limit.max_recording_bytes` | `err:sim.limit_exceeded` | `REQ-PHY-037` |
| 4 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 5 | `true` | `ok(sim.recording_started_state(State, Actor, Frames), receipt.done, [])` | `REQ-PHY-037`, `REQ-PHY-036` |

**The new builder of `cmd:sim.record_start` as definitions (WG-6764).** `sim.recording_started_state` sets `recording` of the session to the builder `sim.started_builder` (`recording-modes.md` section 2.1: "The recording starts from the current state (`initial`) and its hash"; section 3.1: "Frame 0 is the initial state"): `initial` is the state, `initial_hash` its `state_hash`, `inputs` and `events` are empty, `end_step` is `initial.step`, `frames` is `Some` of frame 0 when the payload asks for frames, and `checkpoints` holds a checkpoint at `initial.step` when that step is a multiple of 120 (`CHECKPOINT_INTERVAL`), with the hash of the initial state, and is empty otherwise (owner decision of 2026-12-12, ADR-1170, question Q-R1; replay compares at each checkpoint step, `recording-modes.md` section 2.2 item 4). The run index `run` and the body table `bodies` of the builder are not stated for the session (`SimSession` has no run field, `recording-modes.md` section 2.5 says it holds one), so `sim.run_key` and `sim.body_entries` are named holes (ledger WG-6764, question Q-R3).

```noema sim.record_start
def sim.run_key :: sim_session -> u64.

def sim.body_entries :: sim_session -> array(body_entry).

def sim.no_checkpoints :: array(checkpoint).
sim.no_checkpoints := array.empty().

def sim.no_timed_inputs :: array(timed_input).
sim.no_timed_inputs := array.empty().

def sim.no_timed_events :: array(timed_event).
sim.no_timed_events := array.empty().

def sim.start_checkpoints :: sim_state -> array(checkpoint).
sim.start_checkpoints(S) := ( (step(S) rem 120) == 0 -> [Checkpoint(step(S), enc.state_hash(S))] ; sim.no_checkpoints ).

def sim.field_d :: field_state -> array(vec2).
sim.field_d(F) := d(F).

def sim.frame_zero :: sim_state -> position_frames.
sim.frame_zero(S) :=
    PositionFrames(1, array.len(particles(S)), array.map(sim.particle_position, particles(S)), array.len(rigids(S)),
                   array.map(sim.rigid_pose_of, rigids(S)), array.map(sim.field_d, fields(S))).

def sim.start_frames :: sim_state -> bool -> option(position_frames).
sim.start_frames(S, Frames) := ( Frames -> Some(sim.frame_zero(S)) ; None() ).

def sim.started_builder :: sim_session -> bool -> recording_builder.
sim.started_builder(S, Frames) :=
    RecordingBuilder(scope(S), sim.run_key(S), sim.body_entries(S), config(state(S)), state(S), enc.state_hash(state(S)),
                     sim.no_timed_inputs, sim.start_checkpoints(state(S)), sim.no_timed_events, sim.start_frames(state(S), Frames), step(state(S))).

def sim.recording_started_session :: sim_session -> bool -> sim_session.
sim.recording_started_session(S, Frames) :=
    SimSession(scope(S), mode(S), state(S), bodies(S), constraint_keys(S), pending(S), Some(sim.started_builder(S, Frames)), event_log(S), job(S)).

def sim.recording_started_state :: app_state -> actor_id -> bool -> app_state.
sim.recording_started_state(State, Actor, Frames) :=
    sim.with_session_of(State, Actor, sim.recording_started_session(map.get(sim(session(State)), Actor), Frames)).
```

### cmd:sim.record_stop — Finish a recording

- **Satisfies:** REQ-PHY-037, REQ-PHY-038
- **Gating:** REQ-PHY-037, REQ-PHY-038
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `SimScopeArgs`
- **Result:** `SimReceipt::RecordingStopped { hash }`
- **Errors:** `err:sim.not_initialised`, `err:sim.recording_inactive`, `err:sim.job_active`
- **Undo:** None. No revision is made. The recording is stored as an immutable project-store object under `hash`, and a copy is cached in `derived` (`recording-modes.md` §2.4).
- **Surfaces:** MCP tool `sim_record_stop`; CLI `eidovra sim record stop`. UI: the record button, second press.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-033` |
| 2 | `\+ sim.recording_active(State, Actor)` | `err:sim.recording_inactive` | `REQ-PHY-037` |
| 3 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-033` |
| 4 | `true` | `ok(sim.recording_stopped_state(State, Actor), RecordingStopped(recording.hash_of(State, Actor)), [Store(object_put(recording.hash_of(State, Actor)))])` | `REQ-PHY-037`, `REQ-PHY-038` |

`sim.recording_stopped_state` ends the recording flag and caches a copy in `derived`; no revision is made. The effect `Store(object_put(hash))` writes the immutable object into the project store under `hash` (recording-modes.md section 2.4); it is an object write, not a history entry, because the command changes no document or project.

### cmd:sim.replay — Verify a recording by replay

- **Satisfies:** REQ-PHY-037
- **Gating:** REQ-PHY-037, REQ-PHY-045
- **Effects:** eff:Job
- **Limits:** none
- **Payload:** `ReplayArgs`
- **Result:** `SimReceipt::JobStarted { job }`; the job's output is `ReplayResult` (§2.2 of `recording-modes.md`), delivered by `Command::EffectResult`
- **Errors:** `err:sim.recording_corrupt`, `err:sim.recording_inactive` (when the hash is in neither `derived` nor the project store, `details.hash`; lookup order of `recording-modes.md` §2.4), `err:sim.job_active`
- **Undo:** None.
- **Surfaces:** MCP tool `sim_replay`; CLI `eidovra sim replay`. UI: the replay button of the recordings list.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ recording.found(State, Actor, Recording)` | `err:sim.recording_inactive` | `REQ-PHY-037` |
| 2 | `recording.hash_mismatch(State, Recording)` | `err:sim.recording_corrupt` | `REQ-PHY-037` |
| 3 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-037` |
| 4 | `true` | `ok(State, JobStarted(sim.replay_job_id(Actor, Requester)), [Job(sim.replay_request(Recording, Requester))])` | `REQ-PHY-037`, `REQ-PHY-045` |

A divergence of the replay is the failure of the job, carried on the job's result (`recording-modes.md` section 2.2), and not an outcome of the command, so the table has no row for it. The lookup is `derived` then the project store (recording-modes.md section 2.4); a hash in neither is `err:sim.recording_inactive` with `details.hash`.

Replay always runs as a job: its cost is the recording's step count. The replay does not change the session. To enter a session
from the recording's initial state, use `sim.load_recording` (`recording-modes.md` §2.5).

### cmd:sim.bake — Bake a recording to channels

- **Satisfies:** REQ-PHY-039, REQ-PHY-038
- **Gating:** REQ-PHY-039, REQ-PHY-038, REQ-PHY-045
- **Effects:** eff:Job
- **Limits:** none
- **Payload:** `BakeArgs`
- **Result:** `SimReceipt::JobStarted { job }`; the output is `BakedChannels` (`recording-modes.md` §4.2), stored in `derived`
- **Errors:** `err:sim.recording_corrupt`, `err:sim.body_not_found` (a selected body), `err:sim.recording_inactive` (hash in neither `derived` nor the project store, `recording-modes.md` §2.4), `err:sim.job_active`
- **Undo:** None. Baked channels are derived data (contracts §3).
- **Surfaces:** MCP tool `sim_bake`; CLI `eidovra sim bake`. UI: the bake action of the recordings list. Writing into a clip is a separate ANI or EDIT command.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ recording.found(State, Actor, Recording)` | `err:sim.recording_inactive` | `REQ-PHY-038` |
| 2 | `recording.hash_mismatch(State, Recording)` | `err:sim.recording_corrupt` | `REQ-PHY-039` |
| 3 | `selection.names_missing_body(State, Recording, Selection)` | `err:sim.body_not_found` | `REQ-PHY-039` |
| 4 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-039` |
| 5 | `true` | `ok(State, JobStarted(sim.bake_job_id(Actor, Requester)), [Job(sim.bake_request(Recording, Selection, Requester))])` | `REQ-PHY-039`, `REQ-PHY-038`, `REQ-PHY-045` |

The rows follow the Errors field except `err:sim.recording_inactive`, which is first because the recording must be found before it can be checked (derived). A divergence of the replay is the failure of the job, not an outcome of the command (`recording-modes.md` section 2.2).

## 4. Surfaces summary

| Command | MCP tool | CLI | UI |
|---|---|---|---|
| `physics.body_set` | `physics_body_set` | `physics body set` | node properties panel |
| `physics.body_remove` | `physics_body_remove` | `physics body remove` | node properties panel |
| `physics.collider_add` | `physics_collider_add` | `physics collider add` | viewport collider tool |
| `physics.collider_set` | `physics_collider_set` | `physics collider set` | collider inspector |
| `physics.collider_remove` | `physics_collider_remove` | `physics collider remove` | collider list |
| `physics.constraint_add` | `physics_constraint_add` | `physics constraint add` | constraint tool |
| `physics.constraint_set` | `physics_constraint_set` | `physics constraint set` | constraint inspector |
| `physics.constraint_remove` | `physics_constraint_remove` | `physics constraint remove` | constraint list |
| `sim.init` | `sim_init` | `sim init` | sandbox start |
| `sim.stop` | `sim_stop` | `sim stop` | sandbox close |
| `sim.play` / `sim.pause` | `sim_play` / `sim_pause` | `sim play` / `sim pause` | play, pause |
| `sim.step` | `sim_step` | `sim step` | step, timeline scrub |
| `sim.reset` | `sim_reset` | `sim reset` | reset |
| `sim.set_config` | `sim_set_config` | `sim config` | solver settings |
| `sim.apply_force` / `sim.apply_impulse` | `sim_apply_force` / `sim_apply_impulse` | `sim apply-force` / `sim apply-impulse` | viewport gizmos |
| `sim.move_collider` | `sim_move_collider` | `sim move-collider` | collider gizmo |
| `sim.pin_baked` | `sim_pin_baked` | `sim pin-baked` | recordings list (bake entry) |
| `sim.drag_attachment` | `sim_drag_attachment` | `sim drag-attachment` | attachment handle |
| `sim.drag_release` | `sim_drag_release` | `sim drag-release` | attachment handle release |
| `physics.material_set` | `physics_material_set` | `physics material set` | physical-defaults panel |
| `physics.force_default_set` | `physics_force_default_set` | `physics force-default set` | physical-defaults panel |
| `sim.set_driver` | `sim_set_driver` | `sim set-driver` | sandbox (animation drives it) |
| `sim.set_force_fields` | `sim_set_force_fields` | `sim set-force-fields`, `sim wind` | wind and gravity controls |
| `sim.poke_water` | `sim_poke_water` | `sim poke-water` | water tool |
| `sim.release_forces` | `sim_release_forces` | `sim release-forces` | release button |
| `sim.record_start` / `sim.record_stop` | `sim_record_start` / `sim_record_stop` | `sim record start` / `sim record stop` | record button |
| `sim.replay` | `sim_replay` | `sim replay` | recordings list |
| `sim.bake` | `sim_bake` | `sim bake` | recordings list |
| `sim.load_recording` | `sim_load_recording` | `sim load-recording` | recordings list |

The UI column names the place where a UI owner binds a control; the control names are UI's (`frontend/`). Each command is reachable
from MCP and CLI as the table states; these are generated from the registry (ADR-0010).

## 5. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. The `physics.*` tables begin with the project and document gates in the order of AC-ARCH-160.1 (`err:project.not_found`, then `err:validate.project_not_open`), where the `Errors` field lists them. The `sim.*` tables begin with `err:sim.not_initialised`, and `Actor` is the `ActorId` of the command's envelope, the key of the session (section 1.3).

Where several checks of a table fail, the first row whose `When` holds decides, so the gates come first and then the checks in the order of the `Errors` field, unless the section's Algorithm text states another order (`cmd:sim.step` tests `err:sim.job_active` before its `count` of 0 no-op). The effect of `cmd:sim.record_stop` that stores the recording object is `Store(object_put(hash))`, and the authored `physics.*` commands that change a document have their history entry appended by the transition (ADR-1171, decision D1).
