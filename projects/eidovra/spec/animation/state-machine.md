# Animation state machines

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §3 (the machine definition is project
data; its run-time values are session state), §8 (time enters only through ticks), §12 (no randomness here). The machine
is the base class of the pipeline ([blending.md](blending.md) §1, class 0). Sampling of the current state's clip uses
[time.md](time.md) §2 and [curves.md](curves.md).

A machine has states, each playing a clip; transitions between states with conditions on parameters, an exit rule and a
crossfade duration. The definition is document data and lives in the asset's `AnimationBinding` (model.md §1). Parameter
values and the current state are **runtime** data in the playback session (time.md §4), reproducible from the command log.

## 1. Types

### type:AnimStateMachine

- **Owner:** ANI

```rust
pub struct AnimStateMachine {
    pub id: Id<AnimStateMachine>,                    // prefix asm_
    pub name: MachineName,                           // 1..=64 bytes, [a-z][a-z0-9_]*
    pub entry: StateName,                            // a key of states (INV-ANI-011)
    pub params: OrdMap<StateParamName, StateParam>,  // at most MAX_PARAMS_PER_MACHINE (64)
    pub states: OrdMap<StateName, AnimState>,        // at most MAX_STATES_PER_MACHINE (256)
    pub transitions: OrdMap<TransitionKey, AnimTransition>,  // at most MAX_TRANSITIONS_PER_MACHINE (1024)
}

pub struct MachineName(pub SmolStr);
pub struct StateName(pub SmolStr);
pub struct StateParamName(pub SmolStr);            // same grammar as StateName

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct TransitionKey { pub from: StateName, pub to: StateName }   // at most one transition per ordered pair
```

### type:AnimState

- **Owner:** ANI

```rust
pub struct AnimState {
    pub clip: Id<Clip>,                 // a clip of the same document (REQ-ANI-002)
    pub speed_permille: u32,            // 1 ..= 8000; state local time advances at this rate (time.md §3.1 rule)
    pub cycle_offset: TimeUs,           // 0 ..= clip duration; local time when the state is entered
}
```

### type:StateParam

- **Owner:** ANI

```rust
pub struct StateParam { pub kind: StateParamKind, pub default: StateParamValue }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StateParamKind { Float, Int, Bool, Trigger }

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum StateParamValue {
    Float(f64),          // finite
    Int(i32),
    Bool(bool),
    Trigger(bool),       // true = pending; consumed by the transition that uses it (§5)
}
```

`StateParam.default` kind must equal `kind` (INV-ANI-012).

### type:AnimTransition

- **Owner:** ANI

```rust
pub struct AnimTransition {
    pub duration: TimeUs,                 // crossfade, 0 ..= MAX_CROSSFADE_US (10,000,000); 0 means a cut
    pub exit: ExitRule,
    pub conditions: Vector<Condition>,    // all must hold; at most MAX_CONDITIONS_PER_TRANSITION (16); empty = true
    pub priority: u16,                    // higher is tried first
}

pub enum ExitRule {
    Immediate,                            // eligible at any time in the source state
    AtTime(TimeUs),                       // eligible when the source state's local time >= t (an exit time)
    AtEnd,                                // eligible when the source state's local time >= its clip duration
}

pub struct Condition {
    pub param: StateParamName,
    pub op: CompareOp,
    pub value: StateParamValue,           // kind must match the parameter kind (§3)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CompareOp { Eq, Ne, Lt, Le, Gt, Ge }
```

### type:MachineRuntime

- **Owner:** ANI

Session state for the base machine of one playing binding (`PlaybackTarget::Binding`, ADR-0666). Not part of any revision.

```rust
pub struct MachineRuntime {
    pub current: StateName,
    pub state_acc: i128,                                       // exact advance in the current state, in µs × 1000 (§4 step 1); 0 on entry
    pub fade: Option<Fade>,
    pub values: OrdMap<StateParamName, StateParamValue>,       // live values; defaults until set
}

pub struct Fade {
    pub from: StateName,
    pub from_base: TimeUs,        // local time of the source state when the transition was taken (value of §1 state_time)
    pub from_acc: i128,           // exact advance of the source state since then, in µs × 1000
    pub elapsed: TimeUs,          // >= 0, in playhead microseconds
    pub duration: TimeUs,         // > 0
}
```

The local time of the current state is a derived value, never stored:

```text
state_time(machine, rt) = machine.states[rt.current].cycle_offset + floor_div(rt.state_acc, 1000)   (i128 floor division, clamped to i64)
```

```noema sm.state_time
def sm.state_time :: int -> int -> int.
sm.state_time(CycleOffset, StateAcc) := time.clamp_i64(CycleOffset + (StateAcc / 1000)).
```

The block restates `state_time` (REQ-ANI-036). `state_acc` is never negative (§4 step 1 adds `Δ × speed` with `Δ >= 0`), so the truncating `/` of `mechanical-forms.md` §2 is the floor division of the text; the sum is in `i128`, clamped to `i64` by `time.clamp_i64` of time.md §3.1. The same block is used for the from-side time of a fade, `from_base + floor_div(from_acc, 1000)`, with `from_base` in place of `CycleOffset`.


**Initialisation (normative, ADR-0666).** `MachineRuntime::initial(machine)` is the only way a runtime is created or reset:
`current = machine.entry`, `state_acc = 0`, `fade = None`, `values` = the `default` of every parameter (§1, `StateParam`).
`anim.play` creates it when the binding has no runtime, `anim.stop` replaces it, `animstate.set_base` replaces it with
`initial` of the new base and `animstate.clear_base` removes it, in both cases when the document has a playback (time.md §5.3).

`AnimPlayback.machines` (time.md §4) holds at most one entry, for the base machine (`AnimationBinding.base`). Other machines of
the binding are inert and have no runtime.

## 2. Structure rules

### REQ-ANI-034 — A machine is a valid, closed graph

- **Statement:** The entry is a state; every state's clip is a clip of the same document; every transition names two existing states; parameter names and states are unique; sizes are bounded (§1).
- **Priority:** must

#### AC-ANI-034.1 — Validation finds every broken reference

- **Criterion:** For 1,000 generated machines with one injected defect each (missing entry, missing clip, dangling transition end, duplicate state name, 257th state), the validator reports the matching rule in 100 % of cases and the command that would create the defect returns the matching error code (`err:animstate.*`, `err:anim.*`).
- **Verification:** property
- **Class:** exact

- **Formal:** ? The criterion pairs five injected defects (missing entry, missing clip, dangling transition end, duplicate state name, 257th state) with "the matching rule" and "the matching error code (`err:animstate.*`, `err:anim.*`)", but it does not say which validator rule and which error code belong to which defect. Which rule and which error code does each defect map to?

#### AC-ANI-034.2 — Removing a state cascades transitions

- **Criterion:** Removing a non-entry state removes exactly the transitions with that state as `from` or `to` (100 % of 500 generated cases), and removing the entry state returns `err:animstate.entry_state`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, sm.remove_case,
        holds((\+ anim.is_entry_state(C)))
        => holds(anim.remaining_transition_keys(C) == anim.keys_not_touching(C)))
    & all(C2, sm.remove_case,
        holds(anim.is_entry_state(C2))
        => holds(anim.remove_state_result(C2) == Err("animstate.entry_state"))).
evidence := [sampled(gen.RemoveStateCase, 500), universal].
```

#### AC-ANI-034.3 — A state occupied by a runtime is not removed

- **Criterion:** For 1,000 random bindings with a playback whose base runtime has `current` or `fade.from` equal to a non-entry state S, `cmd:animstate.remove_state` for S returns `err:animstate.in_use` in 100 % of cases and changes nothing (the machine, the transitions and every `AnimPlayback` are equal to their prior values); for 1,000 random removals of a state that no runtime of the document occupies, the state and exactly its transitions are removed (100 % of cases).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, anim.occupied_state_case,
        holds(anim.runtime_occupies_non_entry_state(C))
        => (holds(cmd:animstate.remove_state(anim.case_state(C), anim.case_document(C), anim.case_asset(C), anim.case_machine(C), anim.case_occupied_state(C)) == Err("animstate.in_use"))
            & (app.after(anim.case_state(C), cmd:animstate.remove_state(anim.case_state(C), anim.case_document(C), anim.case_asset(C), anim.case_machine(C), anim.case_occupied_state(C))) ~~ anim.case_state(C))))
    & all(C2, anim.unoccupied_state_case,
        holds((\+ anim.any_runtime_occupies(C2)) and (\+ anim.is_entry_state(C2)))
        => holds(anim.state_and_exact_transitions_removed(C2))).
evidence := [sampled(gen.OccupiedStateCase, 1000), sampled(gen.UnoccupiedRemovalCase, 1000)].
```

## 3. Parameters and conditions

- `Float` and `Int` compare with the numeric operators; `Bool` supports `Eq` and `Ne` only; `Trigger` supports `Eq` with
  `Trigger(true)` only (meaning "pending").
- A condition whose operator or value kind does not match the parameter kind is refused (`err:animstate.condition_invalid`).
- Float comparison is the IEEE comparison of two finite `f64` values; no tolerance is applied.

### REQ-ANI-035 — Parameter kinds are enforced everywhere

- **Statement:** Parameter values, defaults and condition values have the kind of their parameter, and a condition with an unsupported operator for its kind is refused.
- **Priority:** must

#### AC-ANI-035.1 — Kind matrix

- **Criterion:** For each of the 4 kinds × 6 operators × 4 value kinds (96 combinations), `animstate.add_param`, `animstate.set_transition` and `animstate.set_param` accept exactly the combinations allowed by this section and refuse the rest with `err:animstate.condition_invalid` or `err:animstate.param_type_mismatch`.
- **Verification:** exhaustive
- **Class:** exact

- **Formal:** ? The criterion enumerates 4 parameter kinds x 6 operators x 4 value kinds (96 combinations) and says three commands accept exactly the combinations of §3. Two points are not settled: `animstate.add_param` takes no operator (so the operator dimension applies only to the conditions of `animstate.set_transition`), and §3 allows `Trigger` with `Eq` only for `Trigger(true)`, while the value-kind dimension has no true/false split. Which combinations are accepted, and which refusal code (`err:animstate.condition_invalid` or `err:animstate.param_type_mismatch`) applies to each refused combination?

#### AC-ANI-035.2 — A value needs a playback

- **Criterion:** `animstate.set_param` on a playback without a runtime of the asset returns `err:animstate.playback_missing` in 100 % of 1,000 cases and changes no state.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds((\+ anim.has_runtime(S, anim.case_asset(S))))
        => (holds(cmd:animstate.set_param(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S), anim.case_param(S), anim.case_value(S)) == Err("animstate.playback_missing"))
            & (app.after(S, cmd:animstate.set_param(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S), anim.case_param(S), anim.case_value(S))) ~~ S))).
evidence := sampled(gen.SetParamState, 1000).
```

## 4. Transition selection (normative)

The base machine is advanced by one **step** per tick, with playhead delta `Δ` (µs, `Δ >= 0`, from time.md §5.1). A step
is a pure function of `(machine, rt, Δ)`:

```text
step(machine, rt, Δ):
  1. rt.state_acc := rt.state_acc + Δ × states[rt.current].speed_permille      (exact i128; no rounding)
  2. if rt.fade is Some(f):
        f.elapsed := f.elapsed + Δ
        f.from_acc := f.from_acc + Δ × states[f.from].speed_permille
  3. if rt.fade is Some(f): no transition is considered (§4.1); go to 6
  4. candidates := [ T for T in machine.transitions where T.from == rt.current ]
     order candidates by (priority descending, TransitionKey.to ascending)
     chosen := the first candidate C with conditions(C) true AND exit(C) satisfied
  5. if chosen is Some(C):
        triggers used by C.conditions are reset to Trigger(false)           (§5)
        if C.duration > 0:
            rt.fade := Some(Fade{ from: rt.current, from_base: state_time(machine, rt), from_acc: 0,
                                  elapsed: 0, duration: C.duration })
        else rt.fade := None
        rt.current := C.to; rt.state_acc := 0                               // local time = states[C.to].cycle_offset
        // The overshoot of this step beyond the exit boundary is discarded, not carried into C.to.
        // A chain of transitions therefore advances one link per step (one tick), never two in one step.
  6. if rt.fade is Some(f) and f.elapsed >= f.duration: rt.fade := None
```

- **conditions(C)** is true when every condition holds on `rt.values`; a condition of an empty list holds.
- **exit(C)** with the source state `S = states[rt.current]` and its clip duration `D_S`, and `T = state_time(machine, rt)`:
  `Immediate` true; `AtTime(t)` true iff `T >= t`; `AtEnd` true iff `T >= D_S`.
- At most **one** transition is taken per step; a transition taken in step `k` cannot be taken again in step `k` (a
  chain of transitions takes one step per link).
- Step 1 accumulates `Δ × speed` exactly, so `state_time` within a state is exact. Because step 5 discards the overshoot
  (above), the result of a sequence of steps depends on how the advance was split into ticks: partition independence is
  **not** guaranteed. The only guarantee is replay equality for identical tick sequences (REQ-ANI-014, AC-ANI-036.2); the
  step rule's consequence is tested in AC-ANI-036.3.

```noema sm.step
def sm.cond_holds :: compare_op -> state_param_value -> state_param_value -> bool.
sm.cond_holds(Op, Live, Value) :=
    case(Live,
         [ Float(A) => case(Value, [ Float(B) => sm.cmp_f64(Op, A, B), _ => false ])
         , Int(A) => case(Value, [ Int(B) => sm.cmp_int(Op, A, B), _ => false ])
         , Bool(A) => case(Value, [ Bool(B) => sm.cmp_eq(Op, A, B), _ => false ])
         , Trigger(A) => case(Value, [ Trigger(B) => case(Op, [ Eq() => ( B == true and A == true ), _ => false ]), _ => false ]) ]).

def sm.cmp_f64 :: compare_op -> f64 -> f64 -> bool.
sm.cmp_f64(Eq(), A, B) := A == B.
sm.cmp_f64(Ne(), A, B) := A \== B.
sm.cmp_f64(Lt(), A, B) := A < B.
sm.cmp_f64(Le(), A, B) := A =< B.
sm.cmp_f64(Gt(), A, B) := A > B.
sm.cmp_f64(Ge(), A, B) := A >= B.

def sm.cmp_int :: compare_op -> int -> int -> bool.
sm.cmp_int(Eq(), A, B) := A == B.
sm.cmp_int(Ne(), A, B) := A \== B.
sm.cmp_int(Lt(), A, B) := A < B.
sm.cmp_int(Le(), A, B) := A =< B.
sm.cmp_int(Gt(), A, B) := A > B.
sm.cmp_int(Ge(), A, B) := A >= B.

def sm.cmp_eq :: compare_op -> bool -> bool -> bool.
sm.cmp_eq(Eq(), A, B) := A == B.
sm.cmp_eq(Ne(), A, B) := A \== B.
sm.cmp_eq(Lt(), _, _) := false.
sm.cmp_eq(Le(), _, _) := false.
sm.cmp_eq(Gt(), _, _) := false.
sm.cmp_eq(Ge(), _, _) := false.

def sm.exit_ok :: exit_rule -> int -> int -> bool.
sm.exit_ok(Immediate(), _, _) := true.
sm.exit_ok(AtTime(Tx), T, _) := T >= anim.us(Tx).
sm.exit_ok(AtEnd(), T, ClipDuration) := T >= ClipDuration.

def sm.before :: anim_state_machine -> transition_key -> transition_key -> bool.
sm.before(M, A, B) :=
    case(map.find(transitions(M), A),
         [ None() => false
         , Some(TA) => case(map.find(transitions(M), B),
                            [ None() => false
                            , Some(TB) => ( priority(TA) > priority(TB) -> true
                                          ; priority(TA) == priority(TB) -> sm.name_less(to(A), to(B))
                                          ; false ) ]) ]).

def sm.name_less :: state_name -> state_name -> bool.
sm.name_less(A, B) := A < B.

def sm.acc :: int -> i128.
sm.acc(X) := X.

def sm.advance :: int -> int -> int -> int.
sm.advance(Acc, Delta, SpeedPermille) := Acc + (Delta * SpeedPermille).

def sm.speed :: anim_state_machine -> state_name -> int.
sm.speed(M, S) := case(map.find(states(M), S), [ Some(St) => speed_permille(St), None() => 1000 ]).

def sm.fade_after_advance :: option(fade) -> int -> anim_state_machine -> option(fade).
sm.fade_after_advance(None(), _, _) := None().
sm.fade_after_advance(Some(F), Delta, M) :=
    Some(Fade(from(F), from_base(F), sm.acc(sm.advance(from_acc(F), Delta, sm.speed(M, from(F)))), TimeUs(anim.us(elapsed(F)) + Delta), duration(F))).

def sm.fade_after_step :: option(fade) -> option(fade).
sm.fade_after_step(None()) := None().
sm.fade_after_step(Some(F)) := ( anim.us(elapsed(F)) >= anim.us(duration(F)) -> None() ; Some(F) ).

def sm.fade_on_take :: state_name -> time_us -> int -> option(fade).
sm.fade_on_take(From, Duration, FromTime) :=
    ( anim.us(Duration) > 0 -> Some(Fade(From, TimeUs(FromTime), sm.acc(0), TimeUs(0), Duration)) ; None() ).

def sm.time_of :: anim_state_machine -> machine_runtime -> int.
sm.time_of(M, Rt) :=
    case(map.find(states(M), current(Rt)),
         [ Some(St) => sm.state_time(anim.us(cycle_offset(St)), state_acc(Rt)), None() => 0 ]).

def sm.leaves :: state_name -> transition_key -> bool.
sm.leaves(Current, K) := from(K) == Current.

def sm.candidates :: anim_state_machine -> state_name -> array(transition_key).
sm.candidates(M, Current) := array.sort(array.filter(sm.leaves(Current), map.keys(transitions(M))), sm.before(M)).

def sm.condition_holds :: machine_runtime -> condition -> bool.
sm.condition_holds(Rt, C) :=
    case(map.find(values(Rt), param(C)), [ Some(V) => sm.cond_holds(op(C), V, value(C)), None() => false ]).

def sm.eligible :: document -> anim_state_machine -> machine_runtime -> transition_key -> bool.
sm.eligible(Doc, M, Rt, K) :=
    case(map.find(transitions(M), K),
         [ None() => false
         , Some(T) => case(map.find(states(M), current(Rt)),
                           [ None() => false
                           , Some(S) => case(map.find(clips(Doc), clip(S)),
                                             [ None() => false
                                             , Some(C) => array.all(conditions(T), sm.condition_holds(Rt))
                                                          and sm.exit_ok(exit(T), sm.time_of(M, Rt), anim.us(duration(C))) ]) ]) ]).

def sm.first_eligible :: document -> anim_state_machine -> machine_runtime -> array(transition_key) -> int -> option(transition_key).
sm.first_eligible(Doc, M, Rt, Ks, I) :=
    (   I >= array.len(Ks) -> None()
    ;   sm.eligible(Doc, M, Rt, array.at(Ks, I)) -> Some(array.at(Ks, I))
    ;   sm.first_eligible(Doc, M, Rt, Ks, I + 1) ).

def sm.reset_trigger :: map(state_param_name, state_param_value) -> condition -> map(state_param_name, state_param_value).
sm.reset_trigger(Values, C) :=
    case(value(C), [ Trigger(_) => map.insert(Values, param(C), Trigger(false)), _ => Values ]).

def sm.take :: anim_state_machine -> machine_runtime -> transition_key -> machine_runtime.
sm.take(M, Rt, K) :=
    case(map.find(transitions(M), K),
         [ None() => Rt
         , Some(T) => MachineRuntime(to(K), sm.acc(0), sm.fade_on_take(current(Rt), duration(T), sm.time_of(M, Rt)), array.fold(sm.reset_trigger, values(Rt), conditions(T))) ]).

def sm.step :: document -> anim_state_machine -> machine_runtime -> int -> machine_runtime.
sm.step(Doc, M, Rt, Delta) :=
    Fade is sm.fade_after_advance(fade(Rt), Delta, M),
    Rt1 is MachineRuntime(current(Rt), sm.acc(sm.advance(state_acc(Rt), Delta, sm.speed(M, current(Rt)))), Fade, values(Rt)),
    case(Fade,
         [ Some(_) => MachineRuntime(current(Rt1), state_acc(Rt1), sm.fade_after_step(Fade), values(Rt1))
         , None() => case(sm.first_eligible(Doc, M, Rt1, sm.candidates(M, current(Rt1)), 0),
                          [ Some(K) => sm.take(M, Rt1, K), None() => Rt1 ]) ]).
```

The block restates the comparison, exit and ordering rules and the arithmetic of steps 1, 2, 5 and 6 of §4 (REQ-ANI-035, REQ-ANI-036, REQ-ANI-037, REQ-ANI-038). Float comparison is the IEEE comparison of two finite `f64` values, with no tolerance (§3); a `Trigger` condition holds only for operator `Eq` and value `Trigger(true)` when the live value is `Trigger(true)`; a condition whose value kind differs from the live kind never holds (the command refuses to store one, `err:animstate.condition_invalid`). `sm.before(A, B)` is the order of step 4: priority descending, then `TransitionKey.to` ascending in the order of `StateName`; the chosen transition is the first, in that order, of the transitions leaving `rt.current` whose conditions all hold and whose `sm.exit_ok` holds with `T = state_time` and `ClipDuration` the duration of the source state's clip. `sm.advance` is the exact `i128` accumulation of steps 1 and 2 (`Δ × speed_permille`, no rounding); `sm.fade_after_advance` adds `Δ` to `elapsed` and `Δ × speed(from)` to `from_acc`; `sm.fade_after_step` is step 6; `sm.fade_on_take` is the `Fade` of step 5 (`From` is the state left, `FromTime` its `state_time` when the transition was taken, `from_acc = 0`, `elapsed = 0`). After a transition is taken `state_acc` is `0` and the overshoot is discarded, as the pseudocode states. A transition key or a state name absent from the machine makes the transition not eligible and not orderable (`sm.before` false, `sm.eligible` false, `sm.take` returns the runtime unchanged), a state whose clip is absent is never left, and such an absent state reads as speed 1000 permille (`sm.speed`) and local time 0 (`sm.time_of`).


**The step as definitions (WG-6739).** The block above is the whole of the step of this section, applied by the `anim` tick subscriber (`time.md` section 10). `sm.step(Doc, M, Rt, Delta)` is `step(machine, rt, Δ)`: steps 1 and 2 are `sm.advance` and `sm.fade_after_advance` (the speed of a state is `sm.speed`, the `speed_permille` of `states[state]`); step 3 is the case on the fade; step 4 is `sm.candidates` (the transitions that leave `rt.current`, sorted by `sm.before`: priority descending, then the target name ascending in the derived order of `StateName`, which for the text of a name is the byte order) and `sm.first_eligible` (the first whose conditions all hold, `sm.condition_holds`, and whose exit holds, `sm.exit_ok` with `T` = `sm.time_of`, the `state_time` of the runtime after step 1, and the duration of the clip of the source state in the document `Doc`); step 5 is `sm.take` (`sm.reset_trigger` for each condition whose value is a `Trigger`, `sm.fade_on_take`, `current := to`, `state_acc := 0`); step 6 is `sm.fade_after_step`. A `Bool` parameter compared with an operator other than `Eq` or `Ne` never holds (`sm.cmp_eq`; the command that would store such a condition is refused, `err:animstate.condition_invalid`). The accumulators `state_acc` and `from_acc` are `i128` in the type, and the kernel has no 128-bit integer (`mechanical-forms.md` section 8): `sm.acc` is the one definition that turns the exact integer of a block into that field, and it is a question for the coordinator (ledger WG-6739); the arithmetic of the step is written in the kernel's exact `int`, which gives the `i128` result of the text.

### 4.1 Eligibility rules (normative)

- **No interruption.** While `rt.fade` is Some, no transition is eligible. A pending trigger stays pending until a transition
  is taken after the fade ends (ADR-0666).
- **No self transition.** A transition with `from == to` is refused when it is set (`err:animstate.self_transition`); the
  machine never holds one.
- **Only the base machine** is stepped (§1, ADR-0666).

### REQ-ANI-036 — Transition choice is deterministic and single

- **Statement:** A step takes at most one transition, chosen by the order of §4 (priority, then target name), and the same machine, runtime and Δ always produce the same result.
- **Priority:** must

#### AC-ANI-036.1 — Order and single take

- **Criterion:** For 5,000 random machines with 1 to 8 transitions from one state and random parameter values, the chosen transition equals the first eligible transition in the order of §4 (reference implementation), and at most one transition changes `current` per step (zero violations).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sm.choice_case,
        holds(1 =< anim.transitions_from_current(C) and anim.transitions_from_current(C) =< 8)
        => holds(anim.stepped_current(C) == anim.reference_first_eligible_target(C) and anim.current_change_count(C) =< 1)).
evidence := sampled(gen.ChoiceCase, 5000).
```

#### AC-ANI-036.2 — Replay equality

- **Criterion:** 1,000 random sequences of 200 steps with random parameter changes give equal `MachineRuntime` values on two independent replays (zero differences).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [random_step_sequences(1000, steps(200), param_changes(random))].
do := [replay_from_same_state, replay_from_same_state].
expect := [machine_runtime_equal].
```

#### AC-ANI-036.3 — Step rule at a transition boundary

- **Criterion:** For 1,000 random source states, each with one `AtTime(t)` transition (`t` in 1 µs to 10 s, speeds 1 to 8000 permille, `state_acc` in its valid range), and one step of advance `Δ` chosen so that `T >= t` first holds in that step: the transition is taken in that step, and `state_time` of the entered state is `states[C.to].cycle_offset` immediately after it, not that value plus the overshoot `Δ × speed − (t − T)`. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sm.boundary_case,
        holds(1 =< anim.us(anim.exit_time(C)) and anim.us(anim.exit_time(C)) =< 10000000
            and 1 =< speed_permille(anim.case_source_state(C)) and speed_permille(anim.case_source_state(C)) =< 8000
            and sm.time_of(anim.case_machine(C), anim.case_runtime(C)) < anim.us(anim.exit_time(C))
            and sm.time_after_advance(C) >= anim.us(anim.exit_time(C)))
        => (holds(current(sm.step(anim.case_document(C), anim.case_machine(C), anim.case_runtime(C), anim.case_delta(C))) == anim.case_exit_to(C))
            & holds(sm.time_of(anim.case_machine(C), sm.step(anim.case_document(C), anim.case_machine(C), anim.case_runtime(C), anim.case_delta(C))) == cycle_offset(anim.case_exit_state_def(C))))).
evidence := sampled(gen.BoundaryCase, 1000).
```

### REQ-ANI-037 — Exit rules are exact

- **Statement:** `Immediate`, `AtTime(t)` and `AtEnd` are eligible exactly when §4 says, with comparisons on the integer local time.
- **Priority:** must

#### AC-ANI-037.1 — Exit boundary

- **Criterion:** For a source state with clip duration 1,000,000 µs and speed 1000, a transition with `AtTime(500000)` is eligible at local time 499,999 µs in 0 cases and at 500,000 µs in 100 % of cases; `AtEnd` is eligible at 999,999 µs in 0 cases and at 1,000,000 µs in 100 % of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((\+ sm.exit_ok(AtTime(500000), 499999, 1000000)) and sm.exit_ok(AtTime(500000), 500000, 1000000)
        and (\+ sm.exit_ok(AtEnd(), 999999, 1000000)) and sm.exit_ok(AtEnd(), 1000000, 1000000)).
evidence := concrete.
```

## 5. Triggers

A `Trigger` parameter is pending from the moment `animstate.set_param` sets `Trigger(true)` until a transition that
lists it in its conditions is taken (§4 step 5). A pending trigger that no taken transition consumes stays pending. The
reset is part of the step, so a trigger fires at most one transition.

### REQ-ANI-038 — Triggers are consumed exactly once

- **Statement:** A trigger parameter causes at most one transition, the transition taken in the step that consumes it, and it is reset to `Trigger(false)` in that step.
- **Priority:** must

#### AC-ANI-038.1 — One trigger, one transition

- **Criterion:** For 1,000 random machines with a trigger used by 2 to 4 transitions, a single `set_param(Trigger(true))` followed by 100 steps produces at most one state change caused by the trigger, and the trigger reads `Trigger(false)` after the step that took the transition (100 % of cases).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sm.trigger_case,
        holds(2 =< anim.trigger_transition_count(C) and anim.trigger_transition_count(C) =< 4)
        => (holds(anim.trigger_caused_changes(C, 100) =< 1)
            & holds(anim.trigger_value_after_take(C, 100) == Trigger(false)))).
evidence := sampled(gen.TriggerCase, 1000).
```

## 6. Crossfades

A transition with `duration > 0` creates a `Fade`. While the fade is active, the machine output for each target is:

```text
w = clamp(elapsed / duration, 0, 1)                     (f64 division of two integers, clamped to [0, 1])
A = sample(from state clip at from_base + floor_div(from_acc, 1000), mapped by its loop mode)
B = sample(current state clip at state_time(machine, rt), mapped by its loop mode)
out[t] = Override(A[t], B[t], w)                        // blending.md §2, with Rest for a target missing on one side
```

- The `from` side keeps advancing in its own clip time: its local time is `from_base + floor(from_acc / 1000)`, where
  `from_acc` is the exact sum of `Δ × speed(from)` since the transition. Both sides use the same exact accumulator rule,
  so the from-side time is additive in the advance; the transition point itself depends on the tick partition (state-machine.md section 4, ADR-0671).
- A target present on one side only is blended against `Rest(t)` on the other side (blending.md §7).
- Discrete targets follow the step rule of blending.md §2.

```noema sm.crossfade
def sm.fade_weight :: i64 -> i64 -> f64.
sm.fade_weight(Elapsed, Duration) :=
    curve.clamp(f64.of_int(Elapsed) / f64.of_int(Duration), 0.0, 1.0).

def sm.fade_from_time :: int -> int -> int.
sm.fade_from_time(FromBase, FromAcc) := time.clamp_i64(FromBase + (FromAcc / 1000)).
```

The block restates `w = clamp(elapsed / duration, 0, 1)` (REQ-ANI-039): one `f64` division of the two integers converted exactly, then the clamp of curves.md §2.1; `duration > 0` while a fade exists. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). The output is `blend.override_*` of blending.md §2 applied with `R = A[t]`, the source-side sample at `sm.fade_from_time`, and `L = B[t]`, the target-side sample at `sm.state_time`, and the weight above; at `elapsed = 0` the weight is `0.0` and at `elapsed >= duration` it is `1.0`, so the endpoint clauses of `blend.override_continuous` return the two samples bit for bit (AC-ANI-039.1). `from_acc` is not negative, so the truncating `/` is the floor division of the text.


### REQ-ANI-039 — Crossfade is the Override rule with a clamped weight

- **Statement:** The crossfade of §6 uses `w = clamp(elapsed / duration, 0, 1)` and the Override blend of blending.md §2 for both sides, and ends exactly when `elapsed >= duration`.
- **Priority:** must

#### AC-ANI-039.1 — Fade endpoints

- **Criterion:** For 1,000 random fades, the output at `elapsed = 0` equals the source-side sample bit for bit, and at `elapsed >= duration` equals the target-side sample bit for bit and the fade is `None` (zero differences).
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, sm.fade_case,
        holds(sm.fade_output_at(F, 0) == sm.source_sample(F))
        & (holds(anim.us(elapsed(F)) >= anim.us(duration(F)))
            => (holds(sm.fade_output(F) == sm.target_sample(F))
                & holds(sm.fade_after_step(Some(F)) == None())))).
evidence := sampled(gen.FadeCase, 1000).
```

#### AC-ANI-039.2 — Duration bounds

- **Criterion:** `animstate.set_transition` with duration `MAX_CROSSFADE_US + 1` returns `err:animstate.crossfade_invalid`; with duration `MAX_CROSSFADE_US` it is accepted; for 1,000 random values in range the stored value equals the input.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:animstate.set_transition(anim.fixture_app_state(), anim.fixture_transition(limit.max_crossfade_us + 1)) == Err("animstate.crossfade_invalid"))
    & holds(app.is_ok(cmd:animstate.set_transition(anim.fixture_app_state(), anim.fixture_transition(limit.max_crossfade_us))))
    & all(D, anim.crossfade_case,
        holds(0 =< anim.us(D) and anim.us(D) =< limit.max_crossfade_us)
        => holds(anim.stored_duration(D) == D)).
evidence := [concrete, concrete, sampled(gen.CrossfadeCase, 1000)].
```

#### AC-ANI-039.3 — Fades are not interrupted

- **Criterion:** For 1,000 random machines with a fade active and a trigger pending, no transition is taken while `rt.fade` is Some, the trigger stays `Trigger(true)` until the fade ends, and the transition taken on the first step after the fade is the first eligible transition of §4 (zero violations).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sm.fade_trigger_case,
        holds(sm.fade_active(C) and sm.trigger_pending(C))
        => (holds(sm.transition_taken_while_fading(C) == None())
            & holds(sm.trigger_value_while_fading(C) == Trigger(true))
            & holds(sm.first_taken_after_fade(C) == sm.first_eligible_after_fade(C)))).
evidence := sampled(gen.FadeTriggerCase, 1000).
```

## 7. Evaluation bounds and cost

- One step costs `O(T_from × C)` where `T_from` is the number of transitions leaving the current state (bounded by 1024)
  and `C` the number of conditions per transition (bounded by 16); a step evaluates no transition beyond the first
  eligible one.
- A step reads only the machine, the runtime and `Δ`; it reads no clock and no random source.

### REQ-ANI-040 — Machine evaluation is bounded and pure

- **Statement:** A machine step is a pure function of (machine, runtime, Δ) with the cost bound above, and it returns a new runtime without mutating its input.
- **Priority:** must

#### AC-ANI-040.1 — Worst-case bound

- **Criterion:** A step on a machine with 1,024 transitions from one state and 16 conditions each evaluates at most 1,024 × 16 = 16,384 condition comparisons (counted by the reference implementation), and takes at most 1 ms on the reference machine of [performance](../performance/) budgets for `anim.evaluate` (measured by `perf-regression`, `PERF` owns the reference machine).
- **Verification:** perf-regression
- **Class:** approximate
- **Tolerance:** 1 ms per step on the reference machine; the comparison count is exact.

- **Test:** ? The criterion is a `perf-regression` check, whose keys are a workload and a hardware id (`WL-`, `HW-`), a percentile and a threshold. The text names none of them: it refers to "the reference machine of performance budgets" and gives a 1 ms bound per step with the comparison count exact. Which `WL-` and `HW-` ids, which percentile, and which threshold criterion does this check use?

#### AC-ANI-040.2 — Only the base machine is stepped; initial runtime

- **Criterion:** For 1,000 random bindings with several machines, the playback holds exactly one runtime (for the base) or none, equal to `MachineRuntime::initial` after `anim.play` on a binding with no runtime; a non-base machine is never stepped (its runtime is absent after 1,000 ticks in every case).
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, anim.binding_machines_case,
        holds(array.len(map.keys(machines(anim.binding_playback(B)))) =< 1)
        & holds(anim.non_base_runtime_absent_after(B, 1000))
        & holds(machines(anim.play_fresh(B)) == map.insert(map.empty(), anim.base_of(B), machine_runtime.initial(anim.base_machine(B))))).
evidence := sampled(gen.BindingMachinesCase, 1000).
```

## 8. Invariants

### INV-ANI-011 — Entry is a state

- **Statement:** `machine.entry` is a key of `machine.states` in every stored machine.
- **Verification:** property

```formal
statement := all(M, anim_state_machine, holds(map.has(states(M), entry(M)))).
evidence := universal.
```

### INV-ANI-012 — Parameter values have their kind

- **Statement:** Every `StateParam::default`, every runtime value and every condition value has the kind of its parameter.
- **Verification:** property

```formal
statement := all(M, anim_state_machine,
        all(N, state_param_name, (holds(map.has(params(M), N)) => holds(value_kind_of(default(map.get(params(M), N))) == kind(map.get(params(M), N)))))
      & all(K, transition_key, (holds(map.has(transitions(M), K))
            => all(C, condition, (holds(array.any(conditions(map.get(transitions(M), K)), Same(C)))
                => holds(value_kind_of(condition_value(C)) == kind(anim.param_of(M, C)))))))
      & all(R, machine_runtime, all(N, state_param_name,
            (holds(map.has(param_values(R), N)) => holds(value_kind_of(map.get(param_values(R), N)) == kind(anim.param_named(M, N))))))).
evidence := universal.
```

### INV-ANI-013 — Transitions reference existing states

- **Statement:** For every stored transition with key `TransitionKey { from, to }`, both names are keys of `states` (no orphan transitions), and no two stored transitions share a key.
- **Verification:** property

```formal
statement := all(M, anim_state_machine,
        all(K, transition_key, (holds(map.has(transitions(M), K))
            => holds(map.has(states(M), from(map.get(transitions(M), K))) and map.has(states(M), to(map.get(transitions(M), K))))))
      & all(K1, transition_key, all(K2, transition_key,
            (holds(map.has(transitions(M), K1) and map.has(transitions(M), K2) and K1 \== K2)
                => holds(transition_key(map.get(transitions(M), K1)) \== transition_key(map.get(transitions(M), K2))))))).
evidence := universal.
```
