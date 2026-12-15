# Time, sampling, playback

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §7.1 (units), §8 (time), §10 (numerics),
§14 (no waiting in the core). Curve evaluation at a sampled time is in [curves.md](curves.md); layer time mapping is
in [blending.md](blending.md) §3; the playback session state is in §4 below.

## 1. Time units

ANI has three time quantities. Each has one representation.

| Quantity | Unit | Representation | Where it appears |
|---|---|---|---|
| Clip time, playhead, key time, event time | microsecond | `TimeUs(i64)` | every clip, channel, key and event |
| Sprite frame duration | millisecond | `u32` (ASE `Frame::duration_ms`, range 1..=65535; contracts §7.1, rulings-r1 R6.4) | ASE frames; converted at clip creation only |
| Wall-clock tick | millisecond | `Timestamp(i64)` (contracts §8) | `Command::App(Tick)`, playback `now` payloads |

Rules:

1. `TimeUs::from_frame_ms(ms: u32) -> TimeUs` is `TimeUs(ms as i64 * 1000)`, defined for `1 <= ms <= 65535`. ASE never passes a value outside that range (rulings-r1 R6.4: a 0 ms import is stored as 1 ms). It is exact.
2. A tick interval `Δms = now − last_tick` (both milliseconds, `Δms >= 0`) becomes `Δµs = Δms × 1000`; playback speed
   is applied by the normative playhead rule of §5.1 (`Δµs = dms × speed_permille`, an exact integer); §3.1 applies to layers only.
3. Timeline time is never a floating-point value in the document. Only the sampled value, never the time, is `f64`.
4. A sprite frame's key time is the sum of the durations of the frames before it in the expanded sequence, in µs
   (`clip-commands.md`, `clip.create_from_tag`). A frame therefore starts at exactly its ASE start time.

### REQ-ANI-010 — Integer timeline time

- **Statement:** Every timeline time in the document and in playback state is an integer number of microseconds. A key, event or playhead value is never stored as a float.
- **Priority:** must

#### AC-ANI-010.1 — Milliseconds convert exactly

- **Criterion:** For every `u32` value `ms` in 1..=65535 (65,535 values, checked exhaustively), `TimeUs::from_frame_ms(ms).0 == ms as i64 * 1000` and `from_frame_ms(ms).0 % 1000 == 0`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Ms, u32, holds(1 =< Ms and Ms =< 65535)
        => holds(anim.us(time_us.from_frame_ms(Ms)) == Ms * 1000 and anim.us(time_us.from_frame_ms(Ms)) rem 1000 == 0)).
evidence := exhaustive.
```

#### AC-ANI-010.2 — Sprite frame starts match ASE start times

- **Criterion:** For 500 random sprites with 1 to 256 frames of durations 1 to 65,535 ms, the key time of frame `i` in a clip created from the sprite's whole frame order equals `1000 × Σ_{j<i} duration_ms[j]`, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ds, array(u32),
        holds(1 =< array.len(Ds) and array.len(Ds) =< 256)
        & all(I, u64, (holds(I < array.len(Ds)) => holds(1 =< array.get(Ds, I) and array.get(Ds, I) =< 65535)))
        => holds(clip.frame_key_times(Ds) == time.frame_starts_us(Ds))).
evidence := sampled(gen.FrameDurations, 500).
```

## 2. Clip-local time and loop modes

Let `D = clip.duration` (µs) and `t` be the requested clip time (`i64`). The **local time** `t'` used for sampling
is computed by `local_time` (normative):

```text
Once:      t' = clamp(t, 0, D)
Loop:      t' = t mod D              (Euclidean remainder: result in [0, D))
PingPong:  P = 2D;  u = t mod P (Euclidean, in [0, P));  t' = if u <= D { u } else { P - u }
```

- `Euclidean remainder` is `r = t % m; if r < 0 { r + m } else { r }` in `i64` with `m > 0`. The product `2D` never
  overflows: `2 × 3.6e9 < 2^63`.
- In `Loop` and `PingPong`, a key at time `D` is reached only by interpolation (its value is not held at `t' = 0`). This
  keeps the wrap continuous for clips whose last key equals the first.
- `local_time` is a total function over `i64` and never panics (contracts §16).

```noema time.local_time
def time.euclid_rem :: i64 -> i64 -> i64.
time.euclid_rem(T, M) :=
    (   T >= 0 -> T rem M
    ;   R is (0 - T) rem M,
        (   R == 0 -> 0 ; M - R ) ).

def time.local_time :: loop_mode -> i64 -> i64 -> i64.
time.local_time(Once(), T, D) := ( T < 0 -> 0 ; T > D -> D ; T ).
time.local_time(Loop(), T, D) := time.euclid_rem(T, D).
time.local_time(PingPong(), T, D) :=
    P is 2 * D,
    U is time.euclid_rem(T, P),
    ( U =< D -> U ; P - U ).
```

The block restates `local_time` (REQ-ANI-011) in exact integer arithmetic on `i64`; `D` is the clip duration, `1 <= D <= MAX_CLIP_DURATION_US`, so `2 * D` does not overflow. `rem` is used only on non-negative operands, as `mechanical-forms.md` §2 requires: for `T < 0` the Euclidean remainder `r = T % m; if r < 0 { r + m } else { r }` of the text equals `M - ((0 - T) rem M)` when that residue is not 0, and `0` otherwise, which is what the block writes. For `T >= 0` it is `T rem M`.


### REQ-ANI-011 — Loop mapping is total and normative

- **Statement:** `local_time` is the only mapping from requested time to sampled time, for every loop mode, and it maps every `i64` into `[0, D]`.
- **Priority:** must

#### AC-ANI-011.1 — Exhaustive small-clip check

- **Criterion:** For every duration `D` in 1..=64 and every `t` in −200..=400 µs, `local_time` returns a value in `[0, D]`, and for `Loop` the value equals `t` mod `D` as a mathematical residue; zero violations.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, time.duration_case, all(T, time.offset_case, all(M, loop_mode,
        holds(0 =< time.local_time(M, T, D) and time.local_time(M, T, D) =< D)
        & (holds(M == Loop())
            => holds(0 =< time.local_time(M, T, D) and time.local_time(M, T, D) < D and (T - time.local_time(M, T, D)) rem D == 0))))).
evidence := exhaustive.
```

#### AC-ANI-011.2 — PingPong symmetry

- **Criterion:** For `D = 1000` µs, `local_time(PingPong, t)` for `t` in 0..=4000 gives 0,1,…,1000,999,…,0,1,… ; the sequence of 4000 values is identical to the reflection rule, zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, time.pingpong_offset,
        holds(time.local_time(PingPong(), T, 1000) == (T rem 2000 =< 1000 -> T rem 2000 ; 2000 - T rem 2000))).
evidence := exhaustive.
```

## 3. Sampling rules

### 3.1 Layer time

A layer that uses a clip plays it at its own rate and offset (`AnimLayer.speed_permille`, `AnimLayer.offset`).
Its clip time is, for playhead `p` (µs):

```text
layer_time(p) = floor( (p × speed_permille) / 1000 ) + offset
```

computed exactly (the blocks write it in the kernel's unbounded `int`, which gives the `i128` result of the text), with floor division toward negative infinity; the result is clamped to `i64`. `speed_permille` is
in `1..=8000` (0 is refused; a paused layer is disabled, not slowed to zero).

```noema time.layer_time
def time.layer_time :: int -> int -> int -> int.
time.layer_time(P, Speed, Offset) := time.clamp_i64(((P * Speed) / 1000) + Offset).

def time.clamp_i64 :: int -> int.
time.clamp_i64(X) :=
    (   X < 0 - 9223372036854775808 -> 0 - 9223372036854775808
    ;   X > 9223372036854775807 -> 9223372036854775807
    ;   X ).
```

The block restates `layer_time(p)` (REQ-ANI-013, AC-ANI-013.4). The playhead is `0 <= p <= limit.max_playhead_us` and `speed_permille >= 1`, so `p * speed_permille` is non-negative and the truncating `/` of `mechanical-forms.md` §2 is the floor division the text asks for; `offset` is added after the division and may be negative. The clamp to `i64` is written out although no value in the stated ranges reaches it.


### 3.2 Time base of procedural and physics values (DEF-ANI-R1-030)

A procedural driver (drivers.md §1) and a recorded driver (drivers.md §2) take their time `p_us` from where the driver lives.
The placements and their time bases are the table of drivers.md §2.1; this file does not repeat them:

- a driver in a **procedural layer** or a **physics layer** uses the absolute playhead `p` of the binding, which is not
  folded by any loop mode and is defined for all `p` in `[0, MAX_PLAYHEAD_US]`;
- a driver in a **clip channel** uses the clip-local time of §2 for the time at which that clip is sampled, so a procedural
  channel of a `Loop` clip repeats with the clip.

The earlier statement that all procedural and recorded drivers are functions of the absolute playhead is withdrawn for clip channels.

### 3.3 Keyed channels

For a keyed channel, `sample(channel, t')` (with `t'` already mapped by §2) returns:

1. no keys: no value (the channel is inactive, contributing nothing);
2. `t' < keys[0].time`: the value of `keys[0]` (hold);
3. `t' >= keys[last].time`: the value of `keys[last]` (hold);
4. otherwise `a` = the greatest index with `keys[a].time <= t'`; if `keys[a].time == t'` the value of `keys[a]`;
   else the segment `a → a+1` evaluated by its `AnimCurve` (curves.md §2).

Step 4 for `Constant` returns `keys[a].value` for every `t' < keys[a+1].time`.

### REQ-ANI-012 — Sampling is a total function over keys

- **Statement:** `sample` of a keyed channel is total over every `t'` in `[0, D]`, returns the hold values outside the key range, and returns the key's own value exactly at key times.
- **Priority:** must

#### AC-ANI-012.1 — Hold and exact key values

- **Criterion:** For a channel with keys at 0, 500 and 1000 µs and values 1.0, 3.0, 2.0, `sample` at −1, 0, 500, 1000 and 1001 µs returns 1.0, 1.0, 3.0, 2.0, 2.0 (the t = −1 and 1001 values are reached only after §2 mapping). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(anim.sample(anim.three_key_fixture(), Once(), 1000, -1) == 1.0
        and anim.sample(anim.three_key_fixture(), Once(), 1000, 0) == 1.0
        and anim.sample(anim.three_key_fixture(), Once(), 1000, 500) == 3.0
        and anim.sample(anim.three_key_fixture(), Once(), 1000, 1000) == 2.0
        and anim.sample(anim.three_key_fixture(), Once(), 1000, 1001) == 2.0).
evidence := concrete.
```

## 4. Playback session state

Playback is session state (contracts §3). It is not part of any revision, is not undoable, and is not persisted except
as the user's preference of loop display. The record is one per document.

Playback targets are checked before deletion. `playback_refers_to_asset(state, document, asset)` is true when some
`AnimPlayback` of `SessionState.animation` for `document` has `PlaybackTarget::Binding { asset }`; `playback_refers_to_clip` is
the same for `PlaybackTarget::Clip`. A deletion for which the check is true is refused with `err:anim.in_use` (AC-ANI-013.7).

A document has no `AnimPlayback` until `anim.play` creates one with a target. Without it, `anim.pause`, `anim.seek`,
`anim.step` and `anim.set_speed` refuse with `err:anim.no_playback` and change nothing; `anim.stop` is a no-op (it creates
no record).

### type:AnimPlayback

- **Owner:** ANI

```rust
// Stored in SessionState.animation: OrdMap<Id<Document>, AnimPlayback>   (ARCH consumes; _interfaces.md)
pub struct AnimPlayback {
    pub target: PlaybackTarget,
    pub state: PlaybackState,
    pub playhead: TimeUs,              // 0 ..= MAX_PLAYHEAD_US
    pub speed_permille: u32,           // 1 ..= 8000
    pub last_tick: Option<Timestamp>,  // time of the last applied tick, or the `now` of the anim.play that started Playing (the base of the next tick); None when Stopped
    pub finished: bool,                // set when a Once clip reached its end; cleared by play or seek
    pub machines: OrdMap<Id<AnimStateMachine>, MachineRuntime>,   // binding targets only; at most one entry, for the base machine; empty for clip targets and for a binding without a base (state-machine.md §1, ADR-0666)
}

```

### type:PlaybackTarget

- **Owner:** ANI

```rust
pub enum PlaybackTarget {
    Binding { asset: Id<Asset> },      // evaluates the asset's binding (blending.md §1)
    Clip { clip: Id<Clip> },           // evaluates one clip alone (preview)
    SceneTimeline { scene: Id<Scene> }, // evaluates the scene timeline of environments/scene-playback.md (ADR-1511)
}
```

### type:PlaybackState

- **Owner:** ANI

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlaybackState { Stopped, Playing, Paused }
```

- `Stopped`: playhead is 0 after `anim.stop`; `finished` may be true.
- `Playing`: ticks advance the playhead (§5).
- `Paused`: the playhead holds; scrubbing is allowed.

### REQ-ANI-013 — Playback state changes only through commands and ticks

- **Statement:** The playhead, state and `last_tick` change only by `anim.play`, `anim.pause`, `anim.stop`, `anim.seek`, `anim.step`, `anim.set_speed` and the tick rule of §5. No other input changes them, and a read of the playback state never changes it.
- **Priority:** must

#### AC-ANI-013.1 — Queries are read-only

- **Criterion:** 10,000 calls of `qry:anim.playback` and `qry:anim.evaluate` in sequence leave `SessionState.animation` equal (`PartialEq`) to its value before the sequence.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(animation(session(anim.after_queries(S, 10000))) == animation(session(S)))).
evidence := universal.
```

#### AC-ANI-013.2 — Restart after a finished Once clip and at the playhead limit

- **Criterion:** `anim.play` on a Once clip with `finished` true sets the playhead to 0, clears `finished`, and the next tick advances it; `anim.play` at a playhead of `MAX_PLAYHEAD_US` sets it to 0 and replaces the base runtime with `MachineRuntime::initial`; in 100 % of 1,000 cases neither returns an error.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, anim_playback,
        holds(anim.play_ok(P))
        & (holds(finished(P) and anim.target_is_once(P))
            => holds(anim.us(playhead(anim.play_restart(P))) == 0 and (\+ finished(anim.play_restart(P))) and anim.next_tick_moves(anim.play_restart(P))))
        & (holds(anim.us(playhead(P)) == limit.max_playhead_us)
            => holds(anim.us(playhead(anim.play_restart(P))) == 0 and machines(anim.play_restart(P)) == anim.initial_base_runtime(P)))).
evidence := sampled(gen.PlaybackRestart, 1000).
```

#### AC-ANI-013.3 — A target change is refused while playing

- **Criterion:** For 1,000 random documents whose playback is `Playing` or `Paused` on target A, `anim.play` naming a different target B returns `err:anim.playback_busy` in 100 % of cases and leaves `SessionState.animation` equal to its prior value; the same command on a playback in `Stopped` is accepted in 100 % of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        (holds((state(anim.case_playback(S)) == Playing() or state(anim.case_playback(S)) == Paused()) and anim.playback_target(anim.case_playback(S)) \== anim.case_target(S)))
            => (holds(cmd:anim.play(S, anim.case_document(S), anim.case_target(S), anim.case_now(S)) == Err("anim.playback_busy"))
                & holds(animation(session(app.after(S, cmd:anim.play(S, anim.case_document(S), anim.case_target(S), anim.case_now(S))))) == animation(session(S)))))
        & all(S2, app_state,
            holds(state(anim.case_playback(S2)) == Stopped())
            => holds(app.is_ok(cmd:anim.play(S2, anim.case_document(S2), anim.case_target(S2), anim.case_now(S2))))).
evidence := [sampled(gen.OpenDocumentState, 1000), sampled(gen.OpenDocumentState, 1000)].
```

#### AC-ANI-013.4 — Edits while playing keep the playhead

- **Criterion:** For 1,000 random bindings `Playing` at a random playhead, an edit that changes a layer's clip (`anim.layer_set`) leaves `playhead`, `state`, `last_tick` and `machines` of the `AnimPlayback` equal to their values before the edit in 100 % of cases, and the next tick returns `Ok` and evaluates the layer at `layer_time(p)` of the new clip (§3.1) in 100 % of cases.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? The first clause (playhead, state, last_tick and machines kept by `anim.layer_set`) is clear. The second clause says the next tick "evaluates the layer at `layer_time(p)` of the new clip", but it does not say which `p` this is (the playhead the edit kept, or the playhead after that tick) nor what performs the evaluation (`qry:anim.evaluate` at that playhead, or the clip time of the tick itself). Which playhead and which evaluation are meant?

## 5. Playback advance and events

### 5.1 Tick rule (normative, ADR-0657, ADR-0668)

On a tick with time `now` (ARCH delivers `Command::App(Tick{ now })`, which dispatches the `anim` `TickSubscriber` of §8
(ADR-0149 §4); the rule below runs for each playing playback in document-id order; contracts §8):

```text
if state != Playing: no change
let base = last_tick.unwrap_or(now)           // set by anim.play (§8); fallback only if last_tick is absent
let now' = max(now, base)                     // a clock moving backwards is clamped (ARCH rule)
let dms = min(now' − base, MAX_TICK_ADVANCE_MS)  // ≥ 0 milliseconds; late ticks capped at 1000 ms (ADR-0668)
let delta = dms × speed_permille              // exact integer: dms × 1000 µs × speed / 1000
let p0 = playhead; p1 = p0 + delta            // i64; not saturated: the stop test below bounds the playhead
if the firings of §5.2 in (p0, p1] number more than MAX_EVENTS_FIRED_PER_TICK:
    p1 = playhead of the last allowed firing, in §5.2 order     // ADR-0668; the rest of this tick is discarded
events fire for (p0, min(p1, MAX_PLAYHEAD_US)] with §5.2 rules
if target is Clip and loop == Once and p1 >= D: playhead = D; state = Stopped; finished = true
else if p1 > MAX_PLAYHEAD_US: playhead = MAX_PLAYHEAD_US; state = Stopped
else playhead = p1
last_tick = if state == Playing { Some(now') } else { None }   // the capped remainder of a late tick is discarded, not replayed;
                                              // a tick that stops playback clears last_tick, as §4 says for Stopped
```

The cap and the firing bound make every tick cost bounded work and emit a bounded number of events. Both are constants of
[limits.md](limits.md) §1 (`MAX_TICK_ADVANCE_MS` = 1000, `MAX_EVENTS_FIRED_PER_TICK` = 65,536). The playhead is still a
function of the initial state and the tick sequence (REQ-ANI-014).

The blocks below name the limits `limit.max_tick_advance_ms`, `limit.max_playhead_us` and `limit.max_events_fired_per_tick`, which the limits table of limits.md declares.


```noema time.tick
def time.tick_base :: option(i64) -> i64 -> i64.
time.tick_base(None(), Now) := Now.
time.tick_base(Some(Last), _) := Last.

def time.tick_now :: i64 -> i64 -> i64.
time.tick_now(Now, Base) := ( Now >= Base -> Now ; Base ).

def time.tick_dms :: i64 -> i64 -> i64.
time.tick_dms(NowP, Base) :=
    Diff is NowP - Base,
    ( Diff > limit.max_tick_advance_ms -> limit.max_tick_advance_ms ; Diff ).

def time.tick_delta :: i64 -> i64 -> i64.
time.tick_delta(Dms, SpeedPermille) := Dms * SpeedPermille.

def time.tick_end :: bool -> bool -> i64 -> i64 -> bool -> anim_tick_end.
time.tick_end(IsOnceClip, _, D, P1, Finished) :=
    (   IsOnceClip == true, P1 >= D -> AnimTickEnd(D, Stopped(), true)
    ;   P1 > limit.max_playhead_us -> AnimTickEnd(limit.max_playhead_us, Stopped(), Finished)
    ;   AnimTickEnd(P1, Playing(), Finished) ).

def time.tick_last :: playback_state -> i64 -> option(i64).
time.tick_last(Playing(), NowP) := Some(NowP).
time.tick_last(Stopped(), _) := None().
time.tick_last(Paused(), _) := None().

def time.cap_firings :: array((int, int)) -> int -> (array((int, int)), int).
time.cap_firings(Firings, P1) :=
    (   array.len(Firings) =< limit.max_events_fired_per_tick -> (Firings, P1)
    ;   Kept is array.tabulate(limit.max_events_fired_per_tick, I, array.at(Firings, I)),
        (Kept, fst(array.at(Kept, limit.max_events_fired_per_tick - 1))) ).
```

The block restates the tick rule of §5.1 in exact `i64` arithmetic (REQ-ANI-014, AC-ANI-014.2, AC-ANI-014.3); `Now`, `Last` and `Base` are millisecond `Timestamp` values and `Delta` is in µs. `time.tick_dms` is `min(now' − base, MAX_TICK_ADVANCE_MS)` with `now' = max(now, base)`, so it is non-negative; `time.tick_delta` is the exact integer `dms × speed_permille` of the text. The playhead after the advance is `p1 = p0 + delta`: `p0 <= limit.max_playhead_us` and `delta <= 1000 * 8000`, so the sum cannot overflow `i64`. `time.tick_end` applies the last four lines of the pseudocode in their order: a Once clip target at or past `D` stops at `D` with `finished = true`, else a playhead past `MAX_PLAYHEAD_US` stops at `MAX_PLAYHEAD_US` and keeps `finished`, else the playhead is `p1` and the state stays `Playing`; `time.tick_last` is `Some(now')` for a playing playback and `None` otherwise. The second argument of `time.tick_end` is unused. Its value is the record `AnimTickEnd` (the playhead, the state and `finished` after the tick; section 10), because a block cannot take a triple apart. `time.cap_firings` takes the firings of the tick in the order of §5.2 as pairs `(playhead, moment)`, and when there are more than `limit.max_events_fired_per_tick` of them keeps the first that many and sets `p1` to the playhead of the last kept one; a firing after that one that has the same playhead is dropped, which is what AC-ANI-054.7 states ("fires no further event in that tick"). The `p1` of the pseudocode is not saturated, so the stop test `p1 > MAX_PLAYHEAD_US` can hold, and the events of the tick fire for `(p0, min(p1, MAX_PLAYHEAD_US)]`: a playhead past the maximum stops at `MAX_PLAYHEAD_US` and fires no event beyond it. The block leaves `p1` unsaturated and uses the same interval.


### 5.3 Clip end, wrap and late ticks (normative, ADR-0657, ADR-0668, ADR-0670)

The table fixes the playback rules that §5.1 and §5.2 leave to the reader. `D` is the clip duration and `L` the loop mode
of the playback's clip (for a binding, of each enabled Clip layer, as in §5.2). Its `Loop` rows are the normative form of
ADR-0657's statement that events fire once per loop cycle; its late-tick and firing-bound rows are ADR-0668.

| Case | `Once` | `Loop` | `PingPong` |
|---|---|---|---|
| Clip target reaches its end (`p1 >= D`) | playhead = `D`, state `Stopped`, `finished` = true (§5.1); no further advance | no stop: the playhead keeps increasing; the clip time is `local_time` of §2 | no stop: the playhead keeps increasing; the clip time turns back at each multiple of `D` |
| Playhead wrap | none: the playhead never wraps | none: the playhead is never folded; only the clip time wraps, at every multiple of `D` | none: the playhead is never folded; the clip time reflects at each multiple of `D` |
| Events across a wrap | none beyond `D` (§5.2 `Once` rule) | a wrap is a forward crossing: an event at `e` fires at every `n × D + e` in `(p0, p1]`, so an event at `0` fires at each wrap | only forward passes fire; an event at `0` fires at each forward-pass start and an event at `D` fires once at each turning point (§5.2) |
| Binding target | the stop rule does not apply (§5.1); layers follow their own clip's row | same as Clip target | same as Clip target |
| Late tick (`now' − last_tick` > 1000 ms) | the advance is capped at `MAX_TICK_ADVANCE_MS`; events fire for the capped interval only; the excess is discarded | same | same |
| Tick that would fire more than 65,536 events | the playhead stops at the 65,536th firing; the rest of the tick is discarded | same | same |
| Clip retimed or its loop mode changed while playing (`clip.set_timing`) | the playhead is kept; the new `D` and loop mode apply from the next tick; a playhead at or beyond the new `D` stops at `D` with `finished` = true | the playhead is kept; the new `D` and loop mode apply from the next tick | same as `Loop` |
| Clip deleted while playing | refused: `clip.delete` returns `err:anim.in_use` (clip-commands.md §3), so no playback holds a missing clip | same | same |
| `animstate.remove_state` of a state a runtime occupies (`current` or `fade.from`) | refused with `err:animstate.in_use` (AC-ANI-034.3); nothing changes | same | same |
| `anim.play` names a different target (another clip or another asset) while `Playing` or `Paused` | refused with `err:anim.playback_busy` (anim-commands.md §3, ADR-0670, AC-ANI-013.3); the playback is unchanged. A target change is made from `Stopped` only | same | same |
| `animstate.set_base` or `animstate.clear_base` while `Playing` or `Paused` (anim-commands.md §6) | the playhead, `state` and `last_tick` are kept. `set_base` replaces the base runtime with `MachineRuntime::initial` of the new base; `clear_base` removes it. No tick creates a runtime: the next tick steps the base runtime if one exists and steps nothing otherwise | same | same |
| A layer clip, a state clip or a driver is edited while `Playing` (`anim.layer_set`, `animstate.set_state`, `clip.set_driver`) | the playhead, `state`, `last_tick` and the machine runtime are kept; the next tick evaluates and fires events against the document as it then stands, and the edit itself fires nothing (AC-ANI-013.4) | same | same |

Seeking never fires events and never changes the playback rules above (§7).

For a `Binding` target the stopping rule of a Once clip does not apply: the playhead keeps increasing up to
`MAX_PLAYHEAD_US`. The base machine in `machines`, if any, takes one step with the same `Δµs` (state-machine.md §4) before the
events are fired. Other machines of the binding are inert and are never stepped (ADR-0666). A binding never stops because of
its machines; `anim.stop` or `anim.pause` does that.

### 5.2 Event firing

Events fire when the playhead moves forward across their time. For a clip target with duration `D` and loop mode:

- `Once`: fire every event with `p0 < time <= min(p1, D)` in `(time, id)` order.
- `Loop`: an event at time `e` (`0 <= e <= D`) fires at every moment `m = n × D + e` with `n >= 0` an integer and
  `p0 < m <= p1`. Events are fired in `(m, time, id)` order, so events of one cycle keep their clip order.
- `PingPong`: only forward passes fire, and the reverse pass fires nothing. A forward pass is the unwrapped interval
  `[n × 2D, n × 2D + D]` (for `n >= 0`), in which the local time `u` of §2 equals `m − n × 2D`. An event at time `e`
  (`0 <= e <= D`, both ends included) fires at every `m = n × 2D + e` with `p0 < m <= p1`, in `(m, time, id)` order. An event
  at `0` fires at the start of each forward pass; an event at `D` fires at the turning point, once.
- `Once`: fire every event with `p0 < time <= min(p1, D)` in `(time, id)` order (no wrap).

```noema time.firing_moments
def time.moments_loop :: i64 -> i64 -> i64 -> i64 -> array(int).
time.moments_loop(E, D, P0, P1) := time.moments_every(E, D, P0, P1).

def time.moments_pingpong :: i64 -> i64 -> i64 -> i64 -> array(int).
time.moments_pingpong(E, D, P0, P1) := time.moments_every(E, 2 * D, P0, P1).

def time.moments_once :: i64 -> i64 -> i64 -> i64 -> array(int).
time.moments_once(E, D, P0, P1) :=
    Upper is ( P1 =< D -> P1 ; D ),
    ( P0 < E, E =< Upper -> [E] ; [] ).

def time.moments_every :: i64 -> i64 -> i64 -> i64 -> array(int).
time.moments_every(E, Period, P0, P1) :=
    (   P1 < E -> []
    ;   First is ( P0 < E -> 0 ; ((P0 - E) / Period) + 1 ),
        Last is (P1 - E) / Period,
        ( Last < First -> [] ; array.tabulate((Last + 1) - First, I, ((First + I) * Period) + E) ) ).

def time.layer_firing_playhead :: int -> int -> int -> int.
time.layer_firing_playhead(M, Offset, SpeedPermille) :=
    time.ceil_div((M - Offset) * 1000, SpeedPermille).

def time.ceil_div :: int -> int -> int.
time.ceil_div(A, B) := (A + (B - 1)) / B.
```

The block restates the moments of §5.2 (REQ-ANI-015). `time.moments_every(E, Period, P0, P1)` lists, in ascending order, every `m = n * Period + E` with `n >= 0` and `P0 < m =< P1`; `Period` is `D` for `Loop` and `2 * D` for `PingPong` (a forward pass starts at every multiple of `2 * D`, and an event at `D` fires at the turning point of that pass once, because only the forward pass has local time `e`). The first `n` is `0` when `P0 < E`, otherwise `(P0 - E) / Period + 1`; the last is `(P1 - E) / Period`; every division has non-negative operands (`P0 >= E` in the second case, `P1 >= E` by the first guard). `time.layer_firing_playhead` is `ceil((m − offset) × 1000 / speed_permille)` in `i128` for a binding layer, where `m > layer_time(p0) >= offset` makes the numerator positive, and `time.ceil_div` is the ceiling of a quotient of positive operands. The order of the firings among the events of one tick (`(m, time, id)`, and for a binding `(p*, layer index, time, id)`) is that of the text and is not repeated in a clause.


For a `Binding` target the rule of each enabled `Clip` layer `L` (blending.md §5) is applied to its unwrapped clip time
`c(p) = layer_time(p)` (time.md §3.1, offset included, no folding): the interval `(c(p0), c(p1)]` is tested against the moments
of the loop mode of `L.clip` as above, with `D` the clip duration. Each firing moment `m` is reported at the playhead
`p* = min { p in (p0, p1] : layer_time(p) >= m }`, computed as `ceil((m − offset) × 1000 / speed_permille)` in `i128`. Events
of a binding are ordered by `(p*, layer index, time, id)`. Layers that are disabled, and channels that are disabled, fire nothing.

Seeking, stepping backwards and stopping never fire events. `anim.step` fires nothing.

### REQ-ANI-014 — Ticks advance playback deterministically

- **Statement:** The playhead, state, `last_tick` and events after a sequence of ticks are a function of the initial playback state and the sequence of tick times. Advancing by the same tick times from the same state gives the same playhead, state and events. Under contracts §8 as amended by rulings-r1 R2.5, a tick may determine session playback state and nothing else: no generated, rendered, simulated or exported value depends on a tick.
- **Priority:** must

#### AC-ANI-014.3 — Late tick is capped

- **Criterion:** A Clip target of duration 2,000,000 µs, `Playing` at speed 1000 with `last_tick` = `now` 0 ms, receives one tick at `now` = 5000 ms. The playhead becomes 1,000,000 µs, `last_tick` becomes 5000 ms, and the events of (0, 1,000,000] fire and no others. A following tick at 5016 ms advances the playhead to 1,016,000 µs. In 100 % of 1,000 random late ticks (`now` up to 3,600,000 ms) the advance is `min(dms, 1000) × speed_permille` µs and no event fires beyond the capped interval.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(anim.us(playhead(anim.late_tick(5000))) == 1000000
        and last_tick(anim.late_tick(5000)) == Some(5000)
        and anim.us(playhead(anim.late_tick_after(5000, 5016))) == 1016000)
    & all(Now, timestamp,
        holds(ui.ts(Now) =< 3600000)
        => holds(anim.us(playhead(anim.late_tick_at(Now))) - anim.us(playhead(anim.late_base()))
                == (ui.ts(Now) > 1000 -> 1000 ; ui.ts(Now)) * 1000
            and anim.max_fired_playhead(anim.late_tick_at(Now)) =< anim.us(playhead(anim.late_base()))
                + (ui.ts(Now) > 1000 -> 1000 ; ui.ts(Now)) * 1000)).
evidence := [concrete, sampled(gen.LateTick, 1000)].
```

#### AC-ANI-014.1 — Replay equality

- **Criterion:** For 1,000 random tick sequences of 500 ticks (interval 0 to 50 ms, speed 1 to 8000 permille), two independent replays from the same state give equal `AnimPlayback` values and equal event lists (zero differences).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [random_tick_sequences(1000, ticks(500), interval_ms(0, 50), speed_permille(1, 8000))].
do := [replay_from_same_state, replay_from_same_state].
expect := [anim_playback_equal, event_lists_equal].
```

#### AC-ANI-014.2 — Exact advance

- **Criterion:** `anim.play` with `now` = 0 ms starts the base. At speed 1000 permille, ticks at 16 ms and 33 ms advance the playhead to 16000 and 33000 µs; at speed 500 the same ticks advance it to 8000 and 16500 µs (integer rule of §5.1). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(anim.playheads_us(1000, [16, 33]) == [16000, 33000]
        and anim.playheads_us(500, [16, 33]) == [8000, 16500]).
evidence := concrete.
```

### REQ-ANI-015 — Events fire once per crossing

- **Statement:** Each event fires exactly once per forward crossing of its time, and never on seek, stop or a backward move.
- **Priority:** must

#### AC-ANI-015.1 — Loop wrap fires each event once per cycle

- **Criterion:** A clip of duration 1,000,000 µs in `Loop` with events at 0 µs and 500,000 µs. `anim.play` with `now` = 0 ms at speed 1000, then four ticks at `now` = 1000, 2000, 3000 and 4000 ms (each advances the playhead by 1000 ms, which `MAX_TICK_ADVANCE_MS` admits), advance the playhead from 0 to 4,000,000 µs. Over the four ticks, in tick order, exactly 8 events fire: the 500,000-event at 500000, 1500000, 2500000 and 3500000, and the 0-event at 1000000, 2000000, 3000000 and 4000000. Zero differences from this list, in `(m, time, id)` order within each tick. (The `now` of `anim.play` is the base of the first tick, §8. A single tick of 4000 ms would advance 1,000,000 µs only, AC-ANI-014.3.)
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(anim.fired_over_ticks(anim.loop_fixture_clip(), 0, [1000, 2000, 3000, 4000])
        == [(500000, anim.event_half()), (1000000, anim.event_zero()), (1500000, anim.event_half()), (2000000, anim.event_zero()),
            (2500000, anim.event_half()), (3000000, anim.event_zero()), (3500000, anim.event_half()), (4000000, anim.event_zero())]
        and anim.us(playhead(anim.loop_fixture_playback_after(0, [1000, 2000, 3000, 4000]))) == 4000000).
evidence := concrete.
```

#### AC-ANI-015.3 — A loop wrap moves the clip time, not the playhead

- **Criterion:** A Clip target of a `Loop` clip with duration 1,000,000 µs and an event at 0 µs, `Playing` at speed 1000 from playhead 900,000 µs, receives one tick that moves the playhead to 1,100,000 µs. The playhead reads 1,100,000 µs (not folded), `qry:anim.evaluate` at that playhead samples the clip at local time 100,000 µs, and the event fires once, at `m` = 1,000,000 µs. The `Once` variant of the same tick stops at 1,000,000 µs with `finished` = true and fires no event after 1,000,000 µs. Zero differences in 1,000 random cases.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? The concrete Loop and Once setups are fully given, but the last sentence asks for zero differences "in 1,000 random cases" and does not say what is drawn at random (the tick times, the starting playhead, the event times, the clip duration, or none of these with the 1,000 cases only repeating the setup). Which inputs vary across the 1,000 cases?

#### AC-ANI-015.2 — Binding and ping-pong firing

- **Criterion:** (a) A binding whose one enabled Clip layer has speed 2000 permille and offset 100000 µs, over a clip of duration 1,000,000 µs in `Loop` with an event at 500,000 µs: `anim.play` at `now` = 0 and one tick at `now` = 500 ms fires exactly one event, at playhead 200000 µs with clip time 500000 µs (`p* = ceil((500000 − 100000) × 1000 / 2000)`; `layer_time(200000) = 500000`). (b) For 1,000 random layers and events, the fired playhead equals `p*` of §5.2 in every case (zero differences). (c) A `PingPong` clip of duration 1000 µs with events at 0 and at 1000 µs, advanced across two turning points, fires the event at 0 at each forward-pass start and the event at 1000 at each turning point, once each, in the order of §5.2 (zero differences).
- **Verification:** property
- **Class:** exact

- **Formal:** ? Parts (a) and (b) are clear. Part (c) says a `PingPong` clip of 1000 µs is "advanced across two turning points" and must fire the event at 0 at each forward-pass start and the event at 1000 at each turning point, once each. It does not give the playhead interval `(p0, p1]` of that advance (the two turning points are at 1000 and 3000 µs when the start is 0), so the expected firing list cannot be fixed. Which interval `(p0, p1]` is meant?

## 6. Stepping

`anim.step { document, direction, unit }` (payload of anim-commands.md §2, `StepDirection`, `StepUnit::Key`) moves the playhead
to the nearest **key time** of the document's playback target (no target is carried in the payload). It refuses with
`err:anim.no_playback` when the document has no `AnimPlayback` (§4):

- For a clip target, the key-time set `K` is the union of the key times of enabled `Keys` channels of the clip, as a
  sorted set of distinct `TimeUs` values (`BTreeSet`, ordered).
- `Next`: the least `k` in `K` with `k > playhead`; `Previous`: the greatest with `k < playhead`. If none exists the
  playhead does not move and the command returns `err:anim.no_step_target`.
- For a binding target, the candidates are, for each enabled `Clip` layer `L`, the playheads `p*` of §5.2 for the key times of
`L.clip` (its enabled `Keys` channels, as in the clip case, placed at every moment of the loop mode that lies in the cycle that
contains `layer_time(playhead)` and the cycle after it). `Next` and `Previous` choose the nearest candidate over all layers
in their direction; no candidate in that direction returns `err:anim.no_step_target`.

### REQ-ANI-016 — Stepping is exact

- **Statement:** A step lands on a key time, never between them, and returns an error rather than a non-key position when no key exists in that direction.
- **Priority:** must

#### AC-ANI-016.1 — Step over a sparse set

- **Criterion:** For 1,000 random clips with 1 to 64 channels and up to 256 keys each, stepping forward and backward from random playheads lands on the expected key time in 100 % of cases, and the boundary case returns `err:anim.no_step_target`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, anim.step_case,
        holds(1 =< anim.channel_count(C) and anim.channel_count(C) =< 64 and anim.max_channel_keys(C) =< 256)
        => ((holds(anim.key_exists_after(C)) => holds(anim.step_result(C, Next()) == Ok(anim.least_key_after(C))))
            & (holds((\+ anim.key_exists_after(C))) => holds(anim.step_result(C, Next()) == Err("anim.no_step_target")))
            & (holds(anim.key_exists_before(C)) => holds(anim.step_result(C, Previous()) == Ok(anim.greatest_key_before(C))))
            & (holds((\+ anim.key_exists_before(C))) => holds(anim.step_result(C, Previous()) == Err("anim.no_step_target"))))).
evidence := sampled(gen.StepCase, 1000).
```

#### AC-ANI-016.2 — Binding stepping lands on the layer key times

- **Criterion:** For 500 random bindings with Clip layers, `anim.step` on a binding lands on the playhead `p*` of a key time of the layer's clip (time.md §5.2 and §6) in 100 % of cases, and a step with no candidate in its direction returns `err:anim.no_step_target`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, anim.binding_step_case,
        holds(anim.has_clip_layers(B))
        => ((holds(anim.binding_candidate_exists(B, Next())) => holds(anim.binding_step_result(B, Next()) == Ok(anim.binding_candidate(B, Next()))))
            & (holds((\+ anim.binding_candidate_exists(B, Next()))) => holds(anim.binding_step_result(B, Next()) == Err("anim.no_step_target")))
            & (holds(anim.binding_candidate_exists(B, Previous())) => holds(anim.binding_step_result(B, Previous()) == Ok(anim.binding_candidate(B, Previous()))))
            & (holds((\+ anim.binding_candidate_exists(B, Previous()))) => holds(anim.binding_step_result(B, Previous()) == Err("anim.no_step_target"))))).
evidence := sampled(gen.BindingStepCase, 500).
```

## 7. Scrubbing and seeking

`anim.seek { document, time }` (anim-commands.md §2) sets the playhead to `time` (µs, `0..=MAX_PLAYHEAD_US`, else `err:anim.playback_time_invalid`);
with no `AnimPlayback` for the document it refuses with `err:anim.no_playback`.
It does not change `state`, does not fire events, and clears `finished`. It does not reset `machines`: the machine runtime is
kept across seeks, and the output at a time is a function of the document, that runtime and the time (REQ-ANI-017). A seek to a time returns the same output as an evaluation at that time with the same machine runtime
(REQ-ANI-017).

### REQ-ANI-017 — Output at a time is a pure function of stored state and time

- **Statement:** `qry:anim.evaluate` and every displayed value depend only on the document, the playback runtime (for machines) and the requested time. Given the same document and runtime, the same time gives bit-identical output on native and browser builds.
- **Priority:** must

#### AC-ANI-017.1 — Bit-identical evaluation across platforms

- **Criterion:** For 500 generated (document, time) pairs covering every ValueKind, the output of `qry:anim.evaluate` on the native and wasm32 builds is identical in every `f64` bit pattern (`to_bits`), zero differences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [pairs(500, document_time, covering(every_value_kind)), builds([native, wasm32])].
reference := native_build.
expect := [f64_to_bits_equal(qry:anim.evaluate)].
tolerance := exact.
```

## 8. Playback command notes

- `anim.play` carries `now: Timestamp` in its payload (the host's clock reading). The core never reads a clock; the
  value enters as input data, so replay from the command log reproduces the playback state. `anim.play` sets
  `last_tick = Some(now)`, so the first tick after it advances from `now` (ADR-0657).
- Restart rule: `anim.play` on a `Clip` target whose `finished` is true, or on a playhead equal to `MAX_PLAYHEAD_US`, first sets
  the playhead to `0`, clears `finished`, and replaces the base runtime with `MachineRuntime::initial` (state-machine.md §1).
  Otherwise the playhead is kept. `anim.play` therefore never fails on a finished clip or at the playhead limit.
- **Wake and tick contract (ADR-0149).** This section is ANI's part of ADR-0149, which closes CI-ANI-04 and CI-ANI-05
  (`animation/_interfaces.md`). ANI supplies one `WakeSource` (ARCH, `architecture/state-model.md` §2.4, ADR-0116) to the
  static registry `WAKE_SOURCES`, with `name: "anim"`. Its `next_wake` is a pure function of the state, and ANI owns no stored wake value:

  ```rust
  pub const PLAYBACK_WAKE_MS: i64 = 16;      // limits.md §1, milliseconds

  // WakeSource { name: "anim", next_wake: anim_next_wake }
  pub fn anim_next_wake(state: &AppState) -> Option<Timestamp> {
      state.session.animation.values()
          .filter(|p| p.state == PlaybackState::Playing)
          .filter_map(|p| p.last_tick)     // Some for every Playing playback (§4)
          .filter_map(|t| Timestamp::new(t.get().saturating_add(PLAYBACK_WAKE_MS)).ok())
          .min()                           // None when no playback is Playing
  }
  ```

- **`anim_next_wake` as a definition (WG-6739).** The Rust text above restated: each `Playing` playback with a `last_tick` of `Some(T)` contributes `T + PLAYBACK_WAKE_MS` when that is a `Timestamp` (`Timestamp::new` accepts `0..=Timestamp::MAX_MS`, `data-model/identity.md`; the `saturating_add` of the text only matters beyond `i64::MAX`, far above `MAX_MS`, so the sum is exact), and the wake is the least contribution, `None()` when there is none. `wake.min_of` and `wake.some_of` (`architecture/transition.md` section 2.3) give the least of the `Some` values; the playbacks are taken in the key order of `SessionState.animation`, which the minimum does not depend on.

```noema anim.next_wake
def anim_next_wake :: app_state -> option(timestamp).
anim_next_wake(State) :=
    Playbacks is map.values(animation(session(State))),
    wake.min_of(wake.some_of(array.tabulate(array.len(Playbacks), I, anim.playback_wake(array.at(Playbacks, I))), 0, array.empty()), 0, None()).

def anim.playback_wake :: anim_playback -> option(timestamp).
anim.playback_wake(P) :=
    ( state(P) == Playing()
      -> case(last_tick(P), [ Some(T) => wake.at_ms(ui.ts(T) + 16), None() => None() ])
      ; None() ).
```

- `anim.play`, `anim.pause` and `anim.stop` emit no `TimerRequest`: each changes only `SessionState.animation`, and its
  result carries no `Effect::Timer` (ADR-0149 §3). A
  `Playing` playback contributes `last_tick + PLAYBACK_WAKE_MS`, so `anim.play` makes the contribution appear and
  `anim.pause` or `anim.stop` make it return `None` (or a value from another playback) by changing the state it reads.
  `finalise` (transition.md §2.3) recomputes the armed wake as the minimum over every contribution and emits
  `Effect::Timer(TimerRequest::WakeAt(e))` or `Effect::Timer(TimerRequest::Cancel)` only when the value differs
  from `SessionState.armed_wake` (ADR-0149 §2). ANI emits no `Cancel`: the `Cancel` of a pause that leaves an
  autosave wake armed is never emitted, because the autosave contribution is still `Some` (REQ-ARCH-126).
- Each `on_tick` (§5.1) that leaves the playback `Playing` sets `last_tick = Some(now')`, so after every such tick the
  contribution is `now' + 16 ms`, which is the 16 ms cadence of the playback. A playback that stops (§5.3) is no longer
  `Playing` and its `last_tick` is `None` (§5.1), so it contributes `None` after that tick.
- Tick delivery is at or after the due time (ARCH TimerRequest contract), so `Δms` may exceed 16; the advance is
  exact up to `MAX_TICK_ADVANCE_MS` (1000 ms) and is capped beyond it (§5.1, §5.3, ADR-0668).
- **Tick subscriber `anim` (ADR-0149 §4).** ANI registers one `TickSubscriber` named `anim` in `TICK_SUBSCRIBERS`:

  ```rust
  // TickSubscriber { name: "anim", on_tick: anim_on_tick }   (ADR-0116 signature)
  pub fn anim_on_tick(state: AppState, now: Timestamp)
      -> Result<(AppState, Vec<Effect>), CommandError>;
  ```

  `cmd:app.tick` calls it after the keyed timers fire, in name order, with the clamped `now`. It applies §5.1 to each
  `Playing` entry of `SessionState.animation` in document-id order, reads and writes only that field, and returns the
  `Effect::Emit` values of §9 in firing order. It reads no other session field and no clock.

## 9. Event emission

When a playback fires an event (§5.2), `on_tick` appends one `Effect::Emit` per event, in firing order:

```text
Effect::Emit(DomainEvent::Owned { namespace: "anim", name: "event_fired",
                                  payload: { document, clip, event, time } })
```

The four-field payload of this text is shorthand: by the Shorthand rule of `architecture/domain-events.md` the payload is a `DetailValue::Map` with the keys of the `evt:` row below, and `time` of the text is the row's `clip_time` (ledger WG-6746, Q10). The event is not persisted: it goes on the in-memory bus and is never stored (INV-ARCH-011), and it reaches an MCP subscriber as JSON (`mcp/hosting.md`).

| Event | Payload | Emitted by |
|---|---|---|
| `evt:anim.event_fired` | `document`, `clip`, `event` (`aev_` id), `playhead` (µs, the firing playhead p or p*), `clip_time` (µs, the event time `e`), `layer` (`anl_` id, or absent for a clip target) | `on_tick` (§5.1) for each fired event |

Events are facts about the playback and never carry commands (ARCH domain events rule). Subscribers that need the event
payload read the clip with `qry:clip.get`.

## 10. The tick subscriber `anim` as definitions (WG-6739)

`anim_on_tick(State, NowC)` is the `on_tick` of §8: it applies the tick rule of §5.1 to each `Playing` entry of `SessionState.animation` in document-id order (the key order of the map), on the state the previous entry left, and returns `Ok` of the new state and the `Effect::Emit` values of §9 in firing order, entry by entry. It returns no `Err`. `NowC` is the clamped `now` that `cmd:app.tick` passes (`architecture/commands.md` section 5, step 4), so `now'` of the rule is `max(NowC, base)` as `time.tick_now` states.

An entry is advanced in these steps, each a definition below: the document of the entry is the one its `OpenDocument` names (`view.branch_document`, `application-shell/view-models.md` section 1: the `Document` of the project that the `BranchDef` of the entry's branch names); `base`, `now'`, `dms` and `delta` are `time.tick_base`, `time.tick_now`, `time.tick_dms` and `time.tick_delta`, with `delta` the `Δµs` of the whole tick; the base machine of a `Binding` target takes the one step of `state-machine.md` section 4 with that `Δµs` before any event fires (§5.3, last paragraph; `sm.step`); the firings of §5.2 in `(p0, p1]` are listed in the order `(playhead, layer index, time, id)` (a clip target has the layer index `0` for every firing, so its order is `(m, time, id)`), cut to `MAX_EVENTS_FIRED_PER_TICK` with `time.cap_firings`, and only the kept firings at or below `MAX_PLAYHEAD_US` fire (events fire for `(p0, min(p1, MAX_PLAYHEAD_US)]`); then `time.tick_end` and `time.tick_last` give the playhead, the state and `last_tick` (§5.1, last four lines). The clip of a clip target and the clips of the layers of a binding are those of the document (`Document.clips`); the binding is the `AnimationBinding` component of the root node of the asset (`model.md` section 1, `type:AnimationBinding`). A `Clip` layer fires only when it is `enabled`; a `Procedural` or `Physics` layer has no clip and fires nothing. The firing moments of a layer are those of the loop mode of its clip over `(layer_time(p0), layer_time(p1)]` (§5.2), each reported at `p*` of `time.layer_firing_playhead`.

An entry is left as it is (no advance, no event, no machine step) when its state is not `Playing`, or when its document, its clip or its asset binding cannot be found: the specification states no step for a playback whose target is missing (ledger WG-6739, row 33; state-model S10 keeps every entry on an open document, and `anim.delete` of a clip in use is refused, §5.3).

The payload of the `Emit` of §9 is the `DetailValue::Map` of the row `evt:anim.event_fired` (ledger WG-6746, Q10). `anim.event_payload(Document, Firing)` has the keys `document`, `clip`, `event`, `playhead`, `clip_time` and, only when the firing has a layer, `layer`. The ids are `DetailValue::Id` of their text form (`data-model/identity.md` section 2, the block `id.text`) with the prefixes of `data-model/prefixes.md` (`doc`, `clp`, `aev`, `anl`); `playhead` and `clip_time` are `DetailValue::Int` of the microseconds of the firing (`AnimFiring.playhead` and `AnimFiring.time`).

```noema anim.event_payload
def anim.id_value :: str -> id(anim_event) -> detail_value.
anim.id_value(Prefix, X) := Id(id.text(Prefix, hi(X), lo(X))).

def anim.payload_empty :: map(str, detail_value).
anim.payload_empty := map.empty().

def anim.payload_base :: id(document) -> anim_firing -> map(str, detail_value).
anim.payload_base(D, F) :=
    map.insert(map.insert(map.insert(map.insert(map.insert(anim.payload_empty,
        "document", anim.id_value("doc", D)),
        "clip", anim.id_value("clp", clip(F))),
        "event", anim.id_value("aev", event(F))),
        "playhead", Int(playhead(F))),
        "clip_time", Int(time(F))).

def anim.payload_with_layer :: map(str, detail_value) -> option(id(anim_layer)) -> map(str, detail_value).
anim.payload_with_layer(M, L) :=
    case(L, [ Some(X) => map.insert(M, "layer", anim.id_value("anl", X)), None() => M ]).

def anim.event_payload :: id(document) -> anim_firing -> detail_value.
anim.event_payload(D, F) := Map(anim.payload_with_layer(anim.payload_base(D, F), layer(F))).
```

### type:AnimFiring

- **Owner:** ANI

One firing of a tick, in the units of §5.2. It is a value of the rule only and is never stored.

```rust
pub struct AnimFiring {
    pub playhead: i64,               // the firing playhead p (clip target: the moment m) or p* (binding), µs
    pub layer_index: u32,            // position of the layer in AnimationBinding.layers; 0 for a clip target
    pub time: i64,                   // the event time e, µs (clip_time)
    pub event: Id<AnimEvent>,
    pub clip: Id<Clip>,
    pub layer: Option<Id<AnimLayer>>, // None for a clip target
}
```

### type:AnimTickEnd

- **Owner:** ANI

The three values that the last four lines of §5.1 give: the playhead, the state and `finished` after the tick.

```rust
pub struct AnimTickEnd { pub playhead: i64, pub state: PlaybackState, pub finished: bool }
```

```noema anim.on_tick
def anim.us :: time_us -> int.
anim.us(T) := case(T, [ TimeUs(V) => V ]).

def anim.document :: app_state -> id(document) -> option(document).
anim.document(State, D) :=
    case(map.find(documents(session(State)), D),
         [ Some(Ds) => view.branch_document(State, D, branch(Ds)), None() => None() ]).

def anim.asset_binding :: document -> id(asset) -> option(animation_binding).
anim.asset_binding(Doc, A) :=
    case(map.find(assets(Doc), A), [ Some(As) => anim.root_binding(As), None() => None() ]).

def anim.root_binding :: asset -> option(animation_binding).
anim.root_binding(As) :=
    case(map.find(nodes(As), root(As)), [ Some(N) => anim.node_binding(N), None() => None() ]).

def anim.node_binding :: node -> option(animation_binding).
anim.node_binding(N) :=
    case(map.find(components(N), AnimationBinding()),
         [ Some(C) => case(C, [ AnimationBinding(B) => Some(B), _ => None() ]), None() => None() ]).

def anim.firing_before :: anim_firing -> anim_firing -> bool.
anim.firing_before(A, B) :=
    (   playhead(A) < playhead(B) -> true
    ;   playhead(A) > playhead(B) -> false
    ;   layer_index(A) < layer_index(B) -> true
    ;   layer_index(A) > layer_index(B) -> false
    ;   time(A) < time(B) -> true
    ;   time(A) > time(B) -> false
    ;   anim.id_less(event(A), event(B)) ).

def anim.id_less :: id(anim_event) -> id(anim_event) -> bool.
anim.id_less(Id(Ha, La), Id(Hb, Lb)) := ( Ha < Hb or ( Ha == Hb and La < Lb ) ).

def anim.moments :: loop_mode -> int -> int -> int -> int -> array(int).
anim.moments(Mode, E, D, P0, P1) :=
    case(Mode, [ Once() => time.moments_once(E, D, P0, P1), Loop() => time.moments_loop(E, D, P0, P1), PingPong() => time.moments_pingpong(E, D, P0, P1) ]).

def anim.event_moments :: clip -> anim_event -> int -> int -> array(int).
anim.event_moments(C, Ev, W0, W1) := anim.moments(loop_mode(C), anim.us(time(Ev)), anim.us(duration(C)), W0, W1).

def anim.firing_playhead :: option(id(anim_layer)) -> int -> int -> int -> int.
anim.firing_playhead(None(), M, _, _) := M.
anim.firing_playhead(Some(_), M, Offset, Speed) := time.layer_firing_playhead(M, Offset, Speed).

def anim.moment_firing :: clip -> anim_event -> option(id(anim_layer)) -> int -> int -> int -> int -> anim_firing.
anim.moment_firing(C, Ev, Layer, LayerIndex, Offset, Speed, M) :=
    AnimFiring(anim.firing_playhead(Layer, M, Offset, Speed), LayerIndex, anim.us(time(Ev)), id(Ev), id(C), Layer).

def anim.event_firings :: clip -> int -> int -> option(id(anim_layer)) -> int -> int -> int -> array(anim_firing) -> anim_event -> array(anim_firing).
anim.event_firings(C, W0, W1, Layer, LayerIndex, Offset, Speed, Acc, Ev) :=
    Ms is anim.event_moments(C, Ev, W0, W1),
    array.concat(Acc, array.tabulate(array.len(Ms), I, anim.moment_firing(C, Ev, Layer, LayerIndex, Offset, Speed, array.at(Ms, I)))).

def anim.clip_firings :: clip -> int -> int -> int -> int -> option(id(anim_layer)) -> int -> array(anim_firing).
anim.clip_firings(C, W0, W1, Offset, Speed, Layer, LayerIndex) :=
    array.fold(anim.event_firings(C, W0, W1, Layer, LayerIndex, Offset, Speed), anim.no_firings, map.values(events(C))).

def anim.layer_firings :: document -> int -> int -> array(anim_layer) -> int -> array(anim_firing).
anim.layer_firings(Doc, P0, P1, Layers, I) :=
    L is array.at(Layers, I),
    case(source(L),
         [ Clip(CId) => case(map.find(clips(Doc), CId),
                             [ Some(C) => ( enabled(L)
                                            -> anim.clip_firings(C,
                                                                 time.layer_time(P0, speed_permille(L), anim.us(offset(L))),
                                                                 time.layer_time(P1, speed_permille(L), anim.us(offset(L))),
                                                                 anim.us(offset(L)), speed_permille(L), Some(id(L)), I)
                                            ; anim.no_firings )
                             , None() => anim.no_firings ])
         , Procedural(_) => anim.no_firings
         , Physics(_) => anim.no_firings ]).

def anim.concat_firings :: array(anim_firing) -> array(anim_firing) -> array(anim_firing).
anim.concat_firings(A, B) := array.concat(A, B).

def anim.target_firings :: document -> playback_target -> int -> int -> array(anim_firing).
anim.target_firings(Doc, Target, P0, P1) :=
    array.sort(
        case(Target,
             [ Clip(CId) => case(map.find(clips(Doc), CId),
                                 [ Some(C) => anim.clip_firings(C, P0, P1, 0, 1000, None(), 0), None() => anim.no_firings ])
             , Binding(A) => case(anim.asset_binding(Doc, A),
                                  [ Some(B) => array.fold(anim.concat_firings, anim.no_firings,
                                                          array.tabulate(array.len(layers(B)), I, anim.layer_firings(Doc, P0, P1, layers(B), I)))
                                  , None() => anim.no_firings ])
             , SceneTimeline(_) => anim.no_firings ]),
        anim.firing_before).

def anim.no_firings :: array(anim_firing).
anim.no_firings := array.empty().

def anim.step_machine :: document -> animation_binding -> int -> map(id(anim_state_machine), machine_runtime) -> id(anim_state_machine) -> map(id(anim_state_machine), machine_runtime).
anim.step_machine(Doc, B, Delta, Machines, K) :=
    case(map.find(machines(B), K),
         [ Some(Mc) => case(map.find(Machines, K),
                            [ Some(Rt) => map.insert(Machines, K, sm.step(Doc, Mc, Rt, Delta)), None() => Machines ])
         , None() => Machines ]).

def anim.step_machines :: document -> playback_target -> map(id(anim_state_machine), machine_runtime) -> int -> map(id(anim_state_machine), machine_runtime).
anim.step_machines(Doc, Target, Machines, Delta) :=
    case(Target,
         [ Binding(A) => case(anim.asset_binding(Doc, A),
                              [ Some(B) => array.fold(anim.step_machine(Doc, B, Delta), Machines, map.keys(Machines)), None() => Machines ])
         , Clip(_) => Machines
         , SceneTimeline(_) => Machines ]).

def anim.is_once_clip :: document -> playback_target -> bool.
anim.is_once_clip(Doc, Target) :=
    case(Target,
         [ Clip(CId) => case(map.find(clips(Doc), CId), [ Some(C) => loop_mode(C) == Once(), None() => false ])
         , Binding(_) => false
         , SceneTimeline(Sc) => case(anim.scene_timeline(Doc, Sc), [ Some(Tl) => loop_mode(Tl) == Once(), None() => false ]) ]).

def anim.clip_duration :: document -> playback_target -> int.
anim.clip_duration(Doc, Target) :=
    case(Target,
         [ Clip(CId) => case(map.find(clips(Doc), CId), [ Some(C) => anim.us(duration(C)), None() => 0 ])
         , Binding(_) => 0
         , SceneTimeline(Sc) => case(anim.scene_timeline(Doc, Sc), [ Some(Tl) => duration_us(Tl), None() => 0 ]) ]).

def anim.scene_timeline :: document -> id(scene) -> option(scene_timeline).
anim.scene_timeline(Doc, Sc) :=
    case(map.find(scenes(Doc), Sc), [ Some(Sn) => timeline(Sn), None() => None() ]).

def anim.target_found :: document -> playback_target -> bool.
anim.target_found(Doc, Target) :=
    case(Target,
         [ Clip(CId) => map.has(clips(Doc), CId)
         , Binding(A) => case(anim.asset_binding(Doc, A), [ Some(_) => true, None() => false ])
         , SceneTimeline(Sc) => map.has(scenes(Doc), Sc) ]).

def anim.projection :: array(anim_firing) -> int -> (int, int).
anim.projection(Firings, I) := (playhead(array.at(Firings, I)), I).

def anim.within_max :: anim_firing -> bool.
anim.within_max(F) := playhead(F) =< limit.max_playhead_us.

def anim.speed :: anim_playback -> int.
anim.speed(P) := speed_permille(P).

def anim.last_of :: option(timestamp) -> option(i64).
anim.last_of(T) := case(T, [ Some(V) => Some(anim.i64_of(ui.ts(V))), None() => None() ]).

def anim.i64_of :: int -> i64.
anim.i64_of(X) := X.

def anim.stamped :: option(i64) -> option(timestamp).
anim.stamped(Ms) := case(Ms, [ Some(V) => Some(Timestamp(V)), None() => None() ]).

def anim.advance :: document -> int -> anim_playback -> (anim_playback, array(anim_firing)).
anim.advance(Doc, Now, P) :=
    Base is time.tick_base(anim.last_of(last_tick(P)), Now),
    NowP is time.tick_now(Now, Base),
    Delta is time.tick_delta(time.tick_dms(NowP, Base), anim.speed(P)),
    P0 is anim.us(playhead(P)),
    Raw is anim.target_firings(Doc, target(P), P0, P0 + Delta),
    Capped is time.cap_firings(array.tabulate(array.len(Raw), I, anim.projection(Raw, I)), P0 + Delta),
    P1 is snd(Capped),
    Kept is array.filter(anim.within_max, array.tabulate(array.len(fst(Capped)), I, array.at(Raw, I))),
    End is time.tick_end(anim.is_once_clip(Doc, target(P)), false, anim.clip_duration(Doc, target(P)), P1, finished(P)),
    ( AnimPlayback(target(P), state(End), TimeUs(playhead(End)), speed_permille(P), anim.stamped(time.tick_last(state(End), NowP)), finished(End),
                   anim.step_machines(Doc, target(P), machines(P), Delta)),
      Kept ).

def anim.fire_effect :: id(document) -> anim_firing -> effect.
anim.fire_effect(D, F) := Emit(Owned("anim", "event_fired", anim.event_payload(D, F))).

def anim.entry_done :: app_state -> array(effect) -> id(document) -> (anim_playback, array(anim_firing)) -> (app_state, array(effect)).
anim.entry_done(State, Effects, D, R) :=
    ( app_state.with_session(State, session_state.with_animation(session(State), map.insert(animation(session(State)), D, fst(R)))),
      array.concat(Effects, array.tabulate(array.len(snd(R)), I, anim.fire_effect(D, array.at(snd(R), I)))) ).

def anim.entry :: timestamp -> (app_state, array(effect)) -> id(document) -> (app_state, array(effect)).
anim.entry(NowC, Acc, D) :=
    State is fst(Acc),
    case(map.find(animation(session(State)), D),
         [ Some(P) => case(anim.document(State, D),
                           [ Some(Doc) => ( state(P) == Playing() and anim.target_found(Doc, target(P))
                                            -> anim.entry_done(State, snd(Acc), D, anim.advance(Doc, ui.ts(NowC), P))
                                            ; Acc )
                           , None() => Acc ])
         , None() => Acc ]).

def anim_on_tick :: app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
anim_on_tick(State, NowC, Requester) :=
    Ok(array.fold(anim.entry(NowC), (State, tick.no_effects), map.keys(animation(session(State))))).
```
