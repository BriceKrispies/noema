# Queries: anim, clip, key, curve, animstate

Owner: ANI. Subsystem index: [index.md](index.md). Queries are pure functions `query(state, request)` (contracts §4): they
never change state, have no effects, and answer for closed projects as well (ADR-0152). Each query names the requirement
it serves; the evaluation semantics are in [blending.md](blending.md), [time.md](time.md) and [curves.md](curves.md).

## 1. Result types

### type:AnimOutput

- **Owner:** ANI

The sampled value of every driven target at one time (blending.md §1). Only targets that a channel drives, or that the
rest map supplies, are present. It is the input of RIG's pose application and of the IK post-process.

```rust
pub type AnimOutput = OrdMap<ChannelTarget, ChannelValue>;   // ordered by ChannelTarget::Ord; deterministic iteration
```

### type:AnimSolvedPose

- **Owner:** ANI

The result of `qry:anim.solved_pose`: the channel-driven output and the solved bone poses after the IK post-process
(blending.md §8, DEF-ANI-R11-360). `output` is never changed by the solve.

```rust
pub struct AnimSolvedPose {
    pub output: AnimOutput,                  // classes 0 to 3 (blending.md §1), as qry:anim.evaluate returns them
    pub bones: OrdMap<BoneId, BonePose>,     // RIG BonePose values of SolvedPose.pose.bones (blending.md §8); rest pose when absent
}
```

### type:ClipInfo

- **Owner:** ANI

```rust
pub struct ClipInfo {
    pub id: Id<Clip>,
    pub name: ClipName,
    pub duration: TimeUs,
    pub loop_mode: LoopMode,
    pub channel_count: u32,
    pub event_count: u32,
    pub key_count: u32,            // keys over all Keys channels
}
```

### type:Referrer

- **Owner:** ANI

```rust
pub struct Referrer { pub rule: SmolStr, pub id: SmolStr }   // rule: "R-ANI-R1" (layer) or "R-ANI-R2" (state); id: the referring id as text
```

### type:FramePlanItem

- **Owner:** ANI

```rust
pub struct FramePlanItem {
    pub index: u32,                // 0-based position in the baked sequence
    pub sample_time: TimeUs,       // clip time the frame is rendered at (drivers.md §3.2 times)
    pub duration_ms: u32,          // frame duration: the clamped ms difference to the next start (see qry:anim.frame_plan), 1 ..= 65535
}

pub struct FramePlan { pub items: Vec<FramePlanItem>, pub total_ms: u64 }
```

## 2. Evaluation queries

### type:AnimQuery — Payload enum of the `anim` namespace

- **Owner:** ANI

One variant per `qry:anim.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum AnimQuery {
    Evaluate { document: Id<Document>, target: PlaybackTarget, time: TimeUs },
    SolvedPose { document: Id<Document>, target: PlaybackTarget, time: TimeUs },
    Playback { document: Id<Document> },
    Onion { document: Id<Document>, target: PlaybackTarget, time: TimeUs, spec: OnionSpec },
    Events { document: Id<Document>, clip: Id<Clip>, from: TimeUs, to: TimeUs },
    FramePlan { document: Id<Document>, clip: Id<Clip>, rate_hz: u32 },
}
```

### qry:anim.evaluate — Sample an animation at a time

- **Satisfies:** REQ-ANI-017, REQ-ANI-026, REQ-ANI-031, REQ-ANI-032, REQ-ANI-033, REQ-ANI-012
- **Gating:** REQ-ANI-017, REQ-ANI-026, REQ-ANI-031, REQ-ANI-032, REQ-ANI-033, REQ-ANI-012
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, target: PlaybackTarget, time: TimeUs }`. For a binding target, `time` is the playhead.
- **Result:** `AnimOutput`.
- **Errors:** `err:document.not_found`; `err:clip.not_found` (clip target); `err:anim.not_found` (binding target without binding); `err:anim.rest_missing` (blending.md §7); `err:anim.recording_unavailable` (drivers.md §2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-017` |
| 2 | `target.is_clip(Target) and \+ clip.exists(State, Document, target.clip(Target))` | `err:clip.not_found` | `REQ-ANI-017` |
| 3 | `target.is_binding(Target) and \+ binding.exists(State, Document, target.asset(Target))` | `err:anim.not_found` | `REQ-ANI-017` |
| 4 | `eval.rest_missing(State, Document, Target)` | `err:anim.rest_missing` | `REQ-ANI-026` |
| 5 | `eval.recording_unavailable(State, Document, Target)` | `err:anim.recording_unavailable` | `REQ-ANI-042` |
| 6 | `true` | `ok(anim.evaluated(State, Document, Target, Time))` | `REQ-ANI-017`, `REQ-ANI-026`, `REQ-ANI-031`, `REQ-ANI-032`, `REQ-ANI-033`, `REQ-ANI-012` |

Semantics:

- **Clip target.** For every enabled keyed or driven channel of the clip, the value at `local_time(time)` (time.md §2 and §3.3);
  procedural channels use the same local time. No layers, no machine, no rest map: the output contains the channel targets only.
- **Binding target.** The pipeline of blending.md §1 for classes 0 to 3 at `time`. Class 4 (IK) writes no channel, so it is not
  in `AnimOutput`; its solved poses are returned by `qry:anim.solved_pose`. The base machine is evaluated with the runtime of the
  playback of the asset when one exists in the session. Without a playback the base machine is evaluated **statically**: its
  entry state at local time `time`, no transitions, default parameter values (state-machine.md §4 is not run).
- The rest map `Rest(asset)` is obtained from the owners' pure rest functions (`_interfaces.md`).

Equal inputs give bit-identical outputs (time.md REQ-ANI-017). The query reads the session playback only; it never advances it.

### qry:anim.solved_pose — Sample an animation after the IK post-process

- **Satisfies:** REQ-ANI-033
- **Gating:** REQ-ANI-033
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, target: PlaybackTarget, time: TimeUs }`, with the same meaning as in `qry:anim.evaluate`.
- **Result:** `AnimSolvedPose` (type above).
- **Errors:** `err:document.not_found`; `err:clip.not_found` (clip target); `err:anim.not_found` (binding target without binding); `err:anim.rest_missing` (blending.md §7); `err:anim.recording_unavailable` (drivers.md §2); `err:anim.ik_failed` (the RIG solve failed; `reason` is the RIG code).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-033` |
| 2 | `target.is_clip(Target) and \+ clip.exists(State, Document, target.clip(Target))` | `err:clip.not_found` | `REQ-ANI-033` |
| 3 | `target.is_binding(Target) and \+ binding.exists(State, Document, target.asset(Target))` | `err:anim.not_found` | `REQ-ANI-033` |
| 4 | `eval.rest_missing(State, Document, Target)` | `err:anim.rest_missing` | `REQ-ANI-026` |
| 5 | `eval.recording_unavailable(State, Document, Target)` | `err:anim.recording_unavailable` | `REQ-ANI-042` |
| 6 | `solve.ik_failed(State, Document, Target, Time)` | `err:anim.ik_failed` | `REQ-ANI-033` |
| 7 | `true` | `ok(anim.solved_pose_of(State, Document, Target, Time))` | `REQ-ANI-033`, `REQ-ANI-013` |

Semantics:

- **Binding target.** `output` is the result of `qry:anim.evaluate` for the same target and time, including the playback runtime
  rule and the static rule of that query. `bones` is built from `output` and the skeleton of the asset, passed through the IK
  adapter of blending.md §8 (`solve_ik`). It holds the `BonePose` of every bone of `SolvedPose.pose.bones` that is a
  `BoneTransform` target of `output` or a bone of an IK chain of the asset (blending.md §8).
- **Clip target.** `output` is the result of `qry:anim.evaluate` for the clip; `bones` is empty, because a clip has no skeleton
  solve.
- **AfterIk.** The static form of this query (no playback runtime, as in drivers.md §3.3) is the solved pose that
  `BakeStage::AfterIk` samples (drivers.md §3.3, step 3).
- The query is pure and changes no state (REQ-ANI-013).

### qry:anim.playback — Read the playback of a document

- **Satisfies:** REQ-ANI-013
- **Gating:** REQ-ANI-013
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `Option<AnimPlayback>` (time.md §4); `None` when no playback was started for the document.
- **Errors:** `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-013` |
| 2 | `true` | `ok(playback.of(State, Document))` | `REQ-ANI-013` |

### qry:anim.onion — Skeletal onion poses

- **Satisfies:** REQ-ANI-051, REQ-ANI-052
- **Gating:** REQ-ANI-051, REQ-ANI-052, REQ-ANI-054
- **Limits:** limit.max_onion_ghosts_per_side, limit.max_clip_duration_us
- **Parameters:** `{ document: Id<Document>, target: PlaybackTarget, time: TimeUs, spec: OnionSpec }` (retarget-onion-playback.md §2).
- **Result:** `Vec<OnionPose>` in ascending offset order, at most 16 entries. Machine-driven channels of ghosts follow ADR-0663
  (retarget-onion-playback.md §2.3); all other channels are evaluated as in `qry:anim.evaluate`.
- **Errors:** `err:document.not_found`; `err:clip.not_found`; `err:anim.not_found`; `err:anim.rest_missing`; `err:anim.recording_unavailable`; `err:anim.onion_spec_invalid` (`before` or `after` above 8, or `step` outside `1..=MAX_CLIP_DURATION_US`). The first five are the errors of `qry:anim.evaluate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-051` |
| 2 | `target.is_clip(Target) and \+ clip.exists(State, Document, target.clip(Target))` | `err:clip.not_found` | `REQ-ANI-051` |
| 3 | `target.is_binding(Target) and \+ binding.exists(State, Document, target.asset(Target))` | `err:anim.not_found` | `REQ-ANI-051` |
| 4 | `eval.rest_missing(State, Document, Target)` | `err:anim.rest_missing` | `REQ-ANI-026` |
| 5 | `eval.recording_unavailable(State, Document, Target)` | `err:anim.recording_unavailable` | `REQ-ANI-042` |
| 6 | `onion.before(Spec) > limit.max_onion_ghosts_per_side or onion.after(Spec) > limit.max_onion_ghosts_per_side or onion.step(Spec) < 1 or onion.step(Spec) > limit.max_clip_duration_us` | `err:anim.onion_spec_invalid` | `REQ-ANI-051`, `REQ-ANI-052` |
| 7 | `true` | `ok(anim.onion_poses(State, Document, Target, Time, Spec))` | `REQ-ANI-051`, `REQ-ANI-052` |

### qry:anim.events — Events crossed by an interval

- **Satisfies:** REQ-ANI-015
- **Gating:** REQ-ANI-015, REQ-ANI-054
- **Limits:** limit.max_playhead_us
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip>, from: TimeUs, to: TimeUs }`. Interval `(from, to]` in clip time, `from < to`.
- **Result:** `Vec<Id<AnimEvent>>`, the events that fire in that interval under the rules of time.md §5.2, in firing order.
- **Errors:** `err:clip.not_found`; `err:anim.playback_time_invalid` (`from >= to`, or a bound outside `0..=MAX_PLAYHEAD_US`). `err:document.not_found` is the document gate of every query of this file.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-015` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-015` |
| 3 | `From >= To or From < 0 or To > limit.max_playhead_us` | `err:anim.playback_time_invalid` | `REQ-ANI-015`, `REQ-ANI-054` |
| 4 | `true` | `ok(anim.events_crossed(State, Document, Clip, From, To))` | `REQ-ANI-015` |

## 3. Clip and key queries

### type:ClipQuery — Payload enum of the `clip` namespace

- **Owner:** ANI

One variant per `qry:clip.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ClipQuery {
    List { document: Id<Document> },
    Get { document: Id<Document>, clip: Id<Clip> },
    Referrers { document: Id<Document>, clip: Id<Clip> },
}
```

### qry:clip.list — List the clips of a document

- **Satisfies:** REQ-ANI-002
- **Gating:** REQ-ANI-002
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `Vec<ClipInfo>` in id order.
- **Errors:** `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-002` |
| 2 | `true` | `ok(clip.infos_in_id_order(State, Document))` | `REQ-ANI-002` |

### qry:clip.get — Read one clip in full

- **Satisfies:** REQ-ANI-001, REQ-ANI-003, REQ-ANI-008
- **Gating:** REQ-ANI-001, REQ-ANI-003, REQ-ANI-008
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip> }`.
- **Result:** `Clip` (model.md §1), every channel, key and event in id order, with keys in time order.
- **Errors:** `err:document.not_found`; `err:clip.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-001` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-001` |
| 3 | `true` | `ok(clip.value_of(State, Document, Clip))` | `REQ-ANI-001`, `REQ-ANI-003`, `REQ-ANI-008` |

### qry:clip.referrers — List what refers to a clip

- **Satisfies:** REQ-ANI-009
- **Gating:** REQ-ANI-009
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip> }`.
- **Result:** `Vec<Referrer>`: layers of every binding of the document (`R-ANI-R1`) and states of every machine (`R-ANI-R2`), in asset id order.
- **Errors:** `err:document.not_found`; `err:clip.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-009` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-009` |
| 3 | `true` | `ok(clip.referrers(State, Document, Clip))` | `REQ-ANI-009` |

### type:KeyQuery — Payload enum of the `key` namespace

- **Owner:** ANI

One variant per `qry:key.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum KeyQuery {
    List { document: Id<Document>, clip: Id<Clip>, channel: Id<Channel> },
}
```

### qry:key.list — List the keys of a channel

- **Satisfies:** REQ-ANI-003, REQ-ANI-018
- **Gating:** REQ-ANI-003, REQ-ANI-018
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip>, channel: Id<Channel> }`.
- **Result:** `Vec<Keyframe>` in time order (the keys themselves, §model.md).
- **Errors:** `err:document.not_found`; `err:clip.not_found`; `err:clip.channel_not_found`; `err:key.driver_not_keys`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-003` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 3 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 4 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-003` |
| 5 | `true` | `ok(channel.keys_in_time_order(State, Document, Clip, Channel))` | `REQ-ANI-003`, `REQ-ANI-018` |

### type:CurveQuery — Payload enum of the `curve` namespace

- **Owner:** ANI

One variant per `qry:curve.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum CurveQuery {
    Value { document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, time: TimeUs },
    Samples { document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, count: u32 },
}
```

### qry:curve.value — Sample one channel at one time, with its segment

- **Satisfies:** REQ-ANI-012, REQ-ANI-019, REQ-ANI-021
- **Gating:** REQ-ANI-012, REQ-ANI-019, REQ-ANI-021
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, time: TimeUs }`.
- **Result:** `CurveSample { value: Option<ChannelValue>, segment: Option<(Id<Keyframe>, Id<Keyframe>)> }`. `segment` is the pair of keys whose segment contains `time` (`None` at or beyond the ends, and for inactive channels).
- **Errors:** `err:document.not_found`; `err:clip.not_found`; `err:clip.channel_not_found`; `err:key.driver_not_keys` (procedural and recorded drivers are sampled by `qry:curve.samples` instead: this query returns `err:key.driver_not_keys` for them).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-012` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-012` |
| 3 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-012` |
| 4 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-012` |
| 5 | `true` | `ok(CurveSample(curve.value_at(State, Document, Clip, Channel, Time), curve.segment_at(State, Document, Clip, Channel, Time)))` | `REQ-ANI-012`, `REQ-ANI-019`, `REQ-ANI-021` |

### qry:curve.samples — Sample a channel for display

- **Satisfies:** REQ-ANI-012, REQ-ANI-019, REQ-ANI-024
- **Gating:** REQ-ANI-012, REQ-ANI-019, REQ-ANI-024, REQ-ANI-054
- **Limits:** limit.min_curve_samples, limit.max_curve_samples
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, count: u32 }`, `2 <= count <= 4096`.
- **Result:** `Vec<(TimeUs, ChannelValue)>` of `count` points at times `round_half_even(j × D / (count − 1))`, `j = 0 .. count − 1`. Times are clip times in `[0, D]` with no loop mapping, so the display shows the whole clip. Procedural and recorded channels are supported.
- **Errors:** `err:document.not_found`; `err:clip.not_found`; `err:clip.channel_not_found`; `err:curve.samples_limit` (count out of range); `err:anim.recording_unavailable`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-024` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-024` |
| 3 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-024` |
| 4 | `Count < limit.min_curve_samples or Count > limit.max_curve_samples` | `err:curve.samples_limit` | `REQ-ANI-024` |
| 5 | `samples.recording_unavailable(State, Document, Clip, Channel)` | `err:anim.recording_unavailable` | `REQ-ANI-042` |
| 6 | `true` | `ok(curve.sample_points(State, Document, Clip, Channel, Count))` | `REQ-ANI-012`, `REQ-ANI-019`, `REQ-ANI-024` |

```noema curve.sample_time
def curve.sample_time :: u64 -> u64 -> u64 -> u64.
curve.sample_time(D, Count, J) := math.round_half_even_div(J * D, Count - 1).
```

`curve.sample_time(D, Count, J)` is the time of point `J` for `J` in `0..Count - 1`, with `D` the clip duration in microseconds. The operands are exact non-negative integers and `math.round_half_even_div` is the block of the same name in `clip-commands.md`; the result is in `0..=D` (the text states times in `[0, D]` with no loop mapping). The count limits are the two rows `limit.min_curve_samples` and `limit.max_curve_samples` of the Limits table of `limits.md`. The Errors line lists `err:curve.samples_limit` before `err:anim.recording_unavailable`, the order of the table: the range of `Count` is a property of the payload, checked at ingestion, and the recording lookup needs a valid request.

## 4. State machine queries

### type:AnimstateQuery — Payload enum of the `animstate` namespace

- **Owner:** ANI

One variant per `qry:animstate.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum AnimstateQuery {
    Describe { document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> },
}
```

### qry:animstate.describe — Summarize a machine

- **Satisfies:** REQ-ANI-034, REQ-ANI-036
- **Gating:** REQ-ANI-034, REQ-ANI-036
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> }`.
- **Result:** `MachineSummary { states: Vec<StateName>, transition_count: u32, reachable: Vec<StateName>, unreachable: Vec<StateName>, rules: Vec<SmolStr> }`. `reachable` is the set of states reachable from `entry` by transition pairs, in name order; `rules` lists the violated `R-ANI-*` rules (empty for a valid machine).
- **Errors:** `err:document.not_found`; `err:anim.not_found`; `err:animstate.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-034` |
| 2 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-034` |
| 3 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 4 | `true` | `ok(animstate.summary(State, Document, Asset, Machine))` | `REQ-ANI-034`, `REQ-ANI-036` |

### qry:anim.frame_plan — Plan the frames of a sprite-frame bake

- **Satisfies:** REQ-ANI-043
- **Gating:** REQ-ANI-043, REQ-ANI-054
- **Limits:** limit.max_rate_hz, limit.max_bake_frames, limit.max_clip_duration_us
- **Generator:** gen.FramePlan
- **Parameters:** `{ document: Id<Document>, clip: Id<Clip>, rate_hz: u32 }`, `1 <= rate_hz <= 1000`.
- **Result:** `FramePlan`. Sample times are the times of drivers.md §3.2 for `R = rate_hz`, converted to milliseconds by round-half-even,
  so the frame starts are `round_half_even(t_j / 1000)`; `duration_ms` of frame `j` is the difference of consecutive starts and
  the last frame ends at the clip duration in ms (`round_half_even(D / 1000)`). Let `s_j = round_half_even(t_j / 1000)` for the
  `M` sample times `t_j` (drivers.md §3.2), and `e = round_half_even(D / 1000)`. The end of frame `j` is `s_{j+1}` for `j < M − 1`,
  and `max(s_{M−1} + 1, e)` for the last frame. Each `duration_ms` is clamped as `max(1, end_j − s_j)`, so every value is in
  `1 ..= 65535` (AC-ANI-043.6). The clamp is the only rule that can change a value: it applies when the clip duration rounds to
  0 ms (for example `D = 1` µs), and `total_ms` (the sum) then can exceed `round_half_even(D / 1000)` by the clamped amount.
  `total_ms` is the sum.
- **Errors:** `err:document.not_found`; `err:clip.not_found`; `err:anim.bake_invalid` (rate outside `1..=1000`); `err:anim.bake_limit_exceeded` (more than 65,536 frames).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document.in_state(State, Document)` | `err:document.not_found` | `REQ-ANI-043` |
| 2 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-043` |
| 3 | `RateHz < 1 or RateHz > limit.max_rate_hz` | `err:anim.bake_invalid` | `REQ-ANI-043`, `REQ-ANI-054` |
| 4 | `drivers.sample_count(State, Document, Clip, RateHz) > limit.max_bake_frames` | `err:anim.bake_limit_exceeded` | `REQ-ANI-043`, `REQ-ANI-054` |
| 5 | `true` | `ok(anim.frame_plan_of(State, Document, Clip, RateHz))` | `REQ-ANI-043` |

```noema anim.frame_plan
def anim.frame_start :: u64 -> u64.
anim.frame_start(T) := math.round_half_even_div(T, 1000).

def anim.frame_end :: array(u64) -> u64 -> u64 -> u64.
anim.frame_end(Starts, E, J) :=
    (   J < array.len(Starts) - 1 -> array.at(Starts, J + 1)
    ;   max(array.at(Starts, J) + 1, E)
    ).

def anim.frame_ms :: array(u64) -> u64 -> u64 -> u64.
anim.frame_ms(Starts, E, J) := max(1, anim.frame_end(Starts, E, J) - array.at(Starts, J)).
```

`Starts` is the array of `anim.frame_start(t_j)` over the `M` sample times `t_j` of drivers.md section 3.2 for `R = RateHz`, in order, and `E` is `anim.frame_start(D)` for the clip duration `D`. The operands are exact non-negative integers; the end of a frame `j < M - 1` is at least `array.at(Starts, J)` because the sample times are non-decreasing, so `anim.frame_end(Starts, E, J) - array.at(Starts, J)` is not negative and the subtraction does not wrap. `duration_ms` of frame `J` is `anim.frame_ms(Starts, E, J)` and `total_ms` is the sum of the `M` values; the clamp `max(1, ..)` is the only rule that can change a value, as the Result line states.

The bound `1 ..= 65535` of AC-ANI-043.6 needs no clause: the sample times are spaced `1 / R` seconds apart with `R >= 1`, so a frame lasts at most 1000 ms, and the last frame lasts at most that too, because `D` exceeds the last sample time by less than one spacing.

```noema gen.FramePlan
def gen.FramePlan :: u64 -> u64 -> frame_plan_case.
gen.FramePlan(Seed, Case) :=
    FramePlanCase(
        rand.pick(seed.derive(Seed, "duration"), Case,
            [rand.range(seed.derive(Seed, "random_duration"), Case, 1, limit.max_clip_duration_us), 1, 499, 500, 999]),
        rand.range(seed.derive(Seed, "rate"), Case, 1, limit.max_rate_hz)).
```

`FramePlanCase(D, RateHz)` is a clip duration in microseconds and a rate; the test creates a clip of duration `D` and calls `qry:anim.frame_plan` with `RateHz`. The durations 1, 499, 500 and 999 are the boundary cases of AC-ANI-043.6; the test depends only on the criterion, not on how often `rand.pick` draws them.

Use: the plan lists what to render and at what durations. Rendering is REN's canonical renderer (through jobs); the frames and cels
are created by ASE commands (`frame.create`, `cel.*`) issued by the caller. ANI does not create frames. This workflow has several
undo steps, one per ASE command (ADR-0665).

## 5. Requirement cross-check

| Query | Requirements |
|---|---|
| `qry:anim.evaluate` | REQ-ANI-012, REQ-ANI-017, REQ-ANI-026, REQ-ANI-031, REQ-ANI-032 |
| `qry:anim.solved_pose` | REQ-ANI-033 |
| `qry:anim.playback` | REQ-ANI-013 |
| `qry:anim.onion` | REQ-ANI-051, REQ-ANI-052 |
| `qry:anim.events` | REQ-ANI-015 |
| `qry:clip.list`, `qry:clip.get`, `qry:clip.referrers` | REQ-ANI-001, REQ-ANI-002, REQ-ANI-009 |
| `qry:key.list`, `qry:curve.value`, `qry:curve.samples` | REQ-ANI-003, REQ-ANI-012, REQ-ANI-018, REQ-ANI-019 |
| `qry:animstate.describe` | REQ-ANI-034, REQ-ANI-036 |
| `qry:anim.frame_plan` | REQ-ANI-043 |

## 6. Surfaces

Queries have no command surface. They are exposed through MCP tools named after the query (`anim_evaluate`, `clip_list`,
`key_list`, `curve_samples`, `animstate_describe`, ...) and through the CLI (`eidovra anim evaluate`, `eidovra clip list`, ...)
by the generated registry (ADR-0010), and they feed the timeline, curve editor (`ui:panel.timeline`) and viewport
(`ui:panel.viewport`) panels.

## 7. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. A query answers `ok(Result)`; the table has no state outcome. `err:document.not_found` is the first row of every query that takes a document, because the lookups of the other rows are made in that document.

The decisions the tables state, by the owner rules of ADR-1160 and the chosen options of WG-6704:

- **No Store.** Queries change no state and emit no effect, so no row of this file appends history; the transition appends history for the document commands of the other files of this area (ADR-1171, decision D1).
- **Order of failing checks.** The rows follow the gates, then the order of the `Errors` field (the order decided for `cmd:sprite.create`), except where the text of the section states another order.
- **Sample count.** `qry:curve.samples` tests the count range (`err:curve.samples_limit`, a property of the payload) before the recording lookup (`err:anim.recording_unavailable`), and its `Errors` field lists them in that order.