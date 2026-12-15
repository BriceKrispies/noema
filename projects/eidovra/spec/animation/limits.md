# Limits: every numeric bound of the animation model

Owner: ANI. Subsystem index: [index.md](index.md). Every constant used by `animation/` is listed here (contracts §17 rule 5).
A limit is enforced at command ingestion and at decoding; exceeding it is always a typed error (errors.md), never a truncation.
Changing a value is a schema decision recorded by an ADR. Curve constants are in [curves.md](curves.md) §8 and are repeated here.

## 1. Constants

| Name | Value | Unit | Enforced by | Error when exceeded |
|---|---|---|---|---|
| `MAX_CLIP_DURATION_US` | 3,600,000,000 | µs (1 hour) | `clip.create`, `clip.set_timing`, `clip.duplicate` | `err:clip.duration_invalid` |
| `MAX_PLAYHEAD_US` | 86,400,000,000 | µs (24 hours) | playback advance, seek | `err:anim.playback_time_invalid` |
| `MAX_CLIPS_PER_DOCUMENT` | 4,096 | clips | `clip.create`, `clip.duplicate`, `clip.retarget`, `clip.create_from_tag` | `err:clip.limit_exceeded` |
| `MAX_CHANNELS_PER_CLIP` | 1,024 | channels | `clip.add_channel`, `clip.retarget` | `err:clip.limit_exceeded` |
| `MAX_KEYS_PER_CHANNEL` | 65,536 | keys | `key.insert`, `anim.key_pose`, `anim.bake_commit`, `clip.import_baked`, expansion of tags | `err:key.limit_exceeded` |
| `MAX_KEYS_PER_CLIP` | 1,048,576 | keys, all channels | as above, and `clip.import_baked` | `err:key.limit_exceeded` |
| `MAX_EVENTS_PER_CLIP` | 4,096 | events | `clip.add_event` | `err:clip.limit_exceeded` |
| `MAX_LAYERS_PER_BINDING` | 32 | layers | `anim.layer_add` | `err:anim.layer_limit_exceeded` |
| `MAX_MASK_ENTRIES` | 256 | entries per layer | `anim.layer_add`, `anim.layer_set` | `err:anim.invalid_mask` |
| `MAX_CHANNELS_PER_LAYER` | 256 | channels per procedural or physics layer | `anim.layer_add`, `anim.layer_set` | `err:anim.layer_channel_limit_exceeded` |
| `MAX_MACHINES_PER_BINDING` | 16 | machines | `animstate.create` | `err:animstate.limit_exceeded` |
| `MAX_STATES_PER_MACHINE` | 256 | states | `animstate.add_state` | `err:animstate.limit_exceeded` |
| `MAX_TRANSITIONS_PER_MACHINE` | 1,024 | transitions | `animstate.set_transition` | `err:animstate.limit_exceeded` |
| `MAX_CONDITIONS_PER_TRANSITION` | 16 | conditions | `animstate.set_transition` | `err:animstate.condition_invalid` |
| `MAX_PARAMS_PER_MACHINE` | 64 | parameters | `animstate.add_param` | `err:animstate.limit_exceeded` |
| `MAX_CROSSFADE_US` | 10,000,000 | µs (10 s) | `animstate.set_transition` | `err:animstate.crossfade_invalid` |
| `MAX_BAKE_SAMPLES` | 1,000,000 | samples per channel in a bake request (a request bound, not a key count; the keys written at commit are bounded by `MAX_KEYS_PER_CHANNEL`) | `anim.bake` | `err:anim.bake_limit_exceeded` |
| `MAX_BAKE_WORK` | 16,000,000 | channel-samples per bake request (`M × channels`) | `anim.bake` | `err:anim.bake_limit_exceeded` |
| `MAX_REDUCE_SAMPLES` | 8,192 | samples per channel when `reduce` is true (a request bound) | `anim.bake` | `err:anim.bake_limit_exceeded` |
| `MAX_IMPORT_KEYS` | 65,536 | keys per `clip.import_baked` command, summed over its bindings (a key-count limit) | `clip.import_baked` | `err:key.limit_exceeded` |
| `MAX_TICK_ADVANCE_MS` | 1,000 | ms of playback advance applied for one tick; the excess of a late tick is discarded (time.md §5.1, ADR-0668) | playback tick | not an error; a cap |
| `MAX_EVENTS_FIRED_PER_TICK` | 65,536 | event firings applied for one tick; a tick that would fire more stops at the last allowed firing (time.md §5.1, ADR-0668) | playback tick | not an error; a cap |
| `MAX_BAKE_FRAMES` | 65,536 | frames | `qry:anim.frame_plan` | `err:anim.bake_limit_exceeded` |
| `MAX_SIMPLIFY_POINTS` | 8,192 | keys | `curve.simplify` | `err:curve.simplify_limit` |
| `MAX_ONION_GHOSTS_PER_SIDE` | 8 | ghosts | `qry:anim.onion` | `err:anim.onion_spec_invalid` |
| `MAX_TEXT_EVENT_PAYLOAD_BYTES` | 256 | bytes | `clip.add_event`, `clip.set_event` | `err:clip.event_payload_invalid` |
| `MAX_NAME_BYTES` | 128 | bytes (clip, channel, sprite-independent names) | every name constructor | `err:clip.invalid_name` |
| `MAX_STATE_NAME_BYTES` | 64 | bytes (machine, state, parameter names) | every name constructor | `err:animstate.invalid_name` |
| `MAX_LAYER_NAME_BYTES` | 64 | bytes | `anim.layer_add` | `err:anim.invalid_name` |
| `MAX_EVENT_NAME_BYTES` | 64 | bytes | `clip.add_event` | `err:clip.event_name_invalid` |
| `MAX_CHANNEL_PARAM_BYTES` | 64 | bytes (`ChannelParamName`) | `clip.add_channel` | `err:clip.target_invalid` |
| `MIN_SPEED_PERMILLE` | 1 | ‰ | playback, `anim.layer_add` | `err:anim.speed_invalid` |
| `MAX_SPEED_PERMILLE` | 8,000 | ‰ | playback, layers, states | `err:anim.speed_invalid` for playback and layers; `err:animstate.speed_invalid` for states |
| `PLAYBACK_WAKE_MS` | 16 | ms (about 60 wakes per second) | `anim.play` | not an error; a scheduling constant |
| `MAX_RATE_HZ` | 1,000 | Hz | bake, frame plan | `err:anim.bake_invalid` |
| `MAX_PROCEDURAL_FREQUENCY_HZ` | 1,000 | Hz | `SineParams`, `NoiseParams` | `err:clip.driver_invalid` |
| `MAX_NOISE_OCTAVES` | 6 | octaves | `NoiseParams` | `err:clip.driver_invalid` |
| `MAX_PROCEDURAL_MAGNITUDE` | 1,000,000 | value units | amplitude, offset, phase | `err:clip.driver_invalid` |
| `MAX_TOLERANCE` | 1,000,000 | value units | `curve.simplify`, `anim.bake` | `err:curve.tolerance_invalid` for `curve.simplify`; `err:anim.bake_invalid` for `anim.bake` |
| `MAX_RETARGET_SCALE` | 1,000,000 | dimensionless (`RetargetMap::scale` bound) | `clip.retarget` | `err:clip.target_invalid` |

The named limits that the decision tables of `commands` and `queries` use are declared here, once each (ADR-1116; forms document section 6.3). Each value is the value of the row of section 1 that has the same meaning (`MAX_CLIP_DURATION_US` is `limit.max_clip_duration_us`); the curve sample rows are stated by `qry:curve.samples` (`2 <= count <= 4096`) and the time scale rows by `cmd:curve.scale_time` (a factor in `1..=16000` permille), which section 1 does not list.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.max_clip_duration_us` | `3600000000` | µs | `REQ-ANI-054` |
| `limit.max_playhead_us` | `86400000000` | µs | `REQ-ANI-054` |
| `limit.max_tick_advance_ms` | `1000` | ms | `REQ-ANI-054` |
| `limit.max_events_fired_per_tick` | `65536` | firings | `REQ-ANI-054` |
| `limit.max_clips_per_document` | `4096` | clips | `REQ-ANI-054` |
| `limit.max_channels_per_clip` | `1024` | channels | `REQ-ANI-054` |
| `limit.max_keys_per_channel` | `65536` | keys | `REQ-ANI-054` |
| `limit.max_keys_per_clip` | `1048576` | keys | `REQ-ANI-054` |
| `limit.max_events_per_clip` | `4096` | events | `REQ-ANI-054` |
| `limit.max_layers_per_binding` | `32` | layers | `REQ-ANI-054` |
| `limit.max_mask_entries` | `256` | entries | `REQ-ANI-054` |
| `limit.max_channels_per_layer` | `256` | channels | `REQ-ANI-054` |
| `limit.max_machines_per_binding` | `16` | machines | `REQ-ANI-054` |
| `limit.max_states_per_machine` | `256` | states | `REQ-ANI-054` |
| `limit.max_transitions_per_machine` | `1024` | transitions | `REQ-ANI-054` |
| `limit.max_conditions_per_transition` | `16` | conditions | `REQ-ANI-054` |
| `limit.max_params_per_machine` | `64` | parameters | `REQ-ANI-054` |
| `limit.max_crossfade_us` | `10000000` | µs | `REQ-ANI-054` |
| `limit.max_bake_samples` | `1000000` | samples | `REQ-ANI-054` |
| `limit.max_bake_work` | `16000000` | channel-samples | `REQ-ANI-054` |
| `limit.max_reduce_samples` | `8192` | samples | `REQ-ANI-054` |
| `limit.max_import_keys` | `65536` | keys | `REQ-ANI-054` |
| `limit.max_bake_frames` | `65536` | frames | `REQ-ANI-054` |
| `limit.max_simplify_points` | `8192` | keys | `REQ-ANI-054` |
| `limit.max_onion_ghosts_per_side` | `8` | ghosts | `REQ-ANI-054` |
| `limit.max_text_event_payload_bytes` | `256` | bytes | `REQ-ANI-054` |
| `limit.max_name_bytes` | `128` | bytes | `REQ-ANI-054` |
| `limit.max_state_name_bytes` | `64` | bytes | `REQ-ANI-054` |
| `limit.max_layer_name_bytes` | `64` | bytes | `REQ-ANI-054` |
| `limit.max_event_name_bytes` | `64` | bytes | `REQ-ANI-054` |
| `limit.min_speed_permille` | `1` | ‰ | `REQ-ANI-054` |
| `limit.max_speed_permille` | `8000` | ‰ | `REQ-ANI-054` |
| `limit.max_rate_hz` | `1000` | Hz | `REQ-ANI-054` |
| `limit.max_tolerance` | `1000000` | value units | `REQ-ANI-054` |
| `limit.min_curve_samples` | `2` | points | `REQ-ANI-024` |
| `limit.max_curve_samples` | `4096` | points | `REQ-ANI-024` |
| `limit.min_time_scale_permille` | `1` | ‰ | `REQ-ANI-003` |
| `limit.max_time_scale_permille` | `16000` | ‰ | `REQ-ANI-003` |

## 2. Curve constants (curves.md §8)

| Name | Value | Use |
|---|---|---|
| `EPS_X` | 1e-7 µs | Bezier time solve tolerance floor (curves.md §2.2) |
| `TOL_REL` | 2^-46 | Bezier time solve tolerance per unit of `Δ` (curves.md §2.2, ADR-0662) |
| `NEWTON_MAX` | 8 | Newton iterations |
| `SLOPE_MIN` | 1e-12 | derivative threshold |
| `BISECT_MAX` | 64 | bisection iterations |
| `QUAT_NLERP_DOT` | 1 − `limit.geo_slerp_parallel_eps` (`1e-12`) | nlerp threshold; defined once in `geometry/tolerances.md` |

## 3. Structural constants (not configurable)

| Quantity | Value | Source |
|---|---|---|
| Target variants | 8 | model.md §1, REQ-ANI-001 |
| Value kinds | 7 | model.md §1 |
| Pipeline classes | 5 (0 to 4) | blending.md §1 |
| Loop modes | 3 | model.md §1 |
| Tangent modes | 4 | model.md §1 |
| Playback states | 3 | time.md §4 |
| Id text length | 30 bytes | DATA identity rules |

## 4. Enforcement order

When one command exceeds several limits, the first failing check in this order is reported: payload size (ingestion), names,
times and values, per-channel and per-key limits, per-clip and per-binding limits, per-document limits.

## 5. Largest admitted bake and reduction requests (normative, ADR-1070)

The request bounds of §1 and the key-count bounds applied at commit together admit the following requests. The workloads
`WL-ANI-BAKE` and `WL-ANI-CURVE` (performance/workloads.md) use these values, with the units of ADR-1070.

Notation: `M` is the sample count of §3.2 of drivers.md, `C` the number of channels in the bake (`C <= MAX_CHANNELS_PER_CLIP`
= 1,024), `U_b = M × C` the AnimBake units of a request, and `U_r` the CurveSimplify units of its reduction. The AnimBake
counter is one key sample evaluated at one bake time of one channel; the CurveSimplify counter is one index of the inner loop
of one popped range (curves.md §6.2). Per channel, the reduction units are `(M − 2)(M − 1) / 2` when `M >= 2`. Every step of
both counters is at most 8,190 units or `M <= 1,000,000` units, below `JOB_STEP_BUDGET_UNITS` = 2^20 = 1,048,576.

| Request | Largest admitted | Bound that binds | `U_b` (AnimBake units) | `U_r` (CurveSimplify units) |
|---|---|---|---|---|
| `anim.bake`, `reduce` false, gate and commit | `M = 65,536` per channel at 1000 Hz, `D = 65,535,000` µs; `C` channels with `M × C <= 1,048,576` | commit: `MAX_KEYS_PER_CLIP` (1,048,576 keys, for a clip with no other keys) and `MAX_KEYS_PER_CHANNEL` (65,536) | 1,048,576 (16 channels of 65,536, or 1,024 channels of 1,024) | 0 |
| `anim.bake`, `reduce` false, gate only | `M = 1,000,000` per channel, `C` channels with `M × C <= 16,000,000` | gate: `MAX_BAKE_SAMPLES` and `MAX_BAKE_WORK`; refused at commit, but the job still runs before the commit decides | 16,000,000 | 0 |
| `anim.bake`, `reduce` true, gate | `M = 8,192` per channel at 1000 Hz, `D = 8,191,000` µs, `C = 1,024` channels | gate: `MAX_REDUCE_SAMPLES` (8,192), `MAX_BAKE_WORK` (16,000,000 >= 8,388,608) and `MAX_CHANNELS_PER_CLIP`; commit admits the result only when its kept keys are within `MAX_KEYS_PER_CLIP` | 8,388,608 | 1,024 × 33,542,145 = 34,347,156,480 |
| `curve.simplify`, one channel | `n = 8,192` keys | request: `MAX_SIMPLIFY_POINTS` (8,192) | 0 | 33,542,145 |

The `reduce` true row is the largest job the gate admits. Its commit outcome depends on the data (the kept keys of each
channel), so the job's units are bounded by the row whatever the data, and the commit refusal of an over-large result does
not change the bound. A request with `M × channels` above `MAX_BAKE_WORK` (16,000,000) is refused at the gate, and a clip with
more than `MAX_KEYS_PER_CLIP` keys in total is refused at commit. Both bounds are unchanged; this table only states the largest
case each admits.

## Testing requirements

[tests.md](tests.md) TEST-ANI-040 checks every row of §1 at the boundary named in its "Enforced by" column. Each row
is covered by one of the acceptance criteria of REQ-ANI-054, which is the requirement that owns the limits of §1.

### REQ-ANI-054 — Every enforced limit refuses exactly at its boundary

- **Statement:** Every row of §1 whose "Error when exceeded" column names an error is enforced at its enforcement point: the
  value at the limit is admitted, and the value one above it (or one below it, for a minimum) is refused with the named error
  and changes nothing. Caps (`MAX_TICK_ADVANCE_MS`, `MAX_EVENTS_FIRED_PER_TICK`) and `PLAYBACK_WAKE_MS` are not errors and are
  covered by AC-ANI-054.7.
- **Priority:** must

#### AC-ANI-054.1 — Clip, channel, key and event limits

- **Criterion:** At the boundary of `MAX_CLIP_DURATION_US` (duration 1 µs and 3,600,000,000 µs admitted; 0 and 3,600,000,001 refused with `err:clip.duration_invalid`), `MAX_CLIPS_PER_DOCUMENT` (4,096 admitted, 4,097th refused with `err:clip.limit_exceeded`), `MAX_CHANNELS_PER_CLIP` (1,024 admitted, 1,025th refused), `MAX_EVENTS_PER_CLIP` (4,096 admitted, 4,097th refused), `MAX_KEYS_PER_CHANNEL` (65,536 admitted, 65,537th refused with `err:key.limit_exceeded`), `MAX_KEYS_PER_CLIP` (1,048,576 admitted, the next refused with `err:key.limit_exceeded`) and `MAX_PLAYHEAD_US` (`anim.seek` to 86,400,000,000 µs admitted, one above refused with `err:anim.playback_time_invalid`): in 100 % of cases, zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The boundary cases run commands whose admission depends on state the text does not name: an open project and document (clip.create, clip.duplicate, clip.set_timing), the clips already in the document (4,096 admitted and the 4,097th refused), the channels and keys already in a clip (clip.add_channel, key.insert), the events already in a clip (clip.add_event), and the playback that anim.seek needs. Which state precedes each boundary, and does "admitted" mean the command returns Ok?

#### AC-ANI-054.2 — Binding and layer limits

- **Criterion:** At `MAX_LAYERS_PER_BINDING` (32 layers admitted, the 33rd refused with `err:anim.layer_limit_exceeded`), `MAX_MASK_ENTRIES` (256 entries admitted, 257 refused with `err:anim.invalid_mask`) and `MAX_CHANNELS_PER_LAYER` (256 channels admitted, 257 refused with `err:anim.layer_channel_limit_exceeded`): in 100 % of cases, zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The layer boundaries run anim.layer_add on a binding of an asset that the text does not describe: how many layers the binding already holds (32 admitted, the 33rd refused), and what the layer spec carries (clip, channels, mask entries). Which fixture is each boundary tested on, and does "admitted" mean the command returns Ok?

#### AC-ANI-054.3 — Machine, state, transition and parameter limits

- **Criterion:** At `MAX_MACHINES_PER_BINDING` (16 admitted, 17th refused with `err:animstate.limit_exceeded`), `MAX_STATES_PER_MACHINE` (256 admitted, 257th refused), `MAX_TRANSITIONS_PER_MACHINE` (1,024 admitted, 1,025th refused), `MAX_PARAMS_PER_MACHINE` (64 admitted, 65th refused), `MAX_CONDITIONS_PER_TRANSITION` (16 admitted, 17th refused with `err:animstate.condition_invalid`) and `MAX_CROSSFADE_US` (10,000,000 µs admitted, 10,000,001 refused with `err:animstate.crossfade_invalid`): in 100 % of cases, zero differences, and a refused command leaves the machine unchanged.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The machine, state, transition, parameter and crossfade boundaries run animstate commands on a binding and machine that the text does not describe: how many machines, states, transitions and parameters already exist, and on which machine the transition or condition is set. The criterion also says a refused command leaves the machine unchanged, which needs a state comparison it does not define. Which fixture is each boundary tested on, and does "admitted" mean the command returns Ok?

#### AC-ANI-054.4 — Bake, reduction, import and frame-plan limits

- **Criterion:** At `MAX_BAKE_SAMPLES` (1,000,000 admitted at the gate, 1,000,001 refused with `err:anim.bake_limit_exceeded`), `MAX_BAKE_WORK` (16,000,000 channel-samples admitted, one more refused), `MAX_REDUCE_SAMPLES` (8,192 admitted with `reduce` true, 8,193 refused, as drivers.md AC-ANI-043.2), `MAX_IMPORT_KEYS` (65,536 keys admitted by `clip.import_baked`, 65,537 refused with `err:key.limit_exceeded`), `MAX_BAKE_FRAMES` (65,536 frames admitted by `qry:anim.frame_plan`, 65,537 refused with `err:anim.bake_limit_exceeded`), `MAX_SIMPLIFY_POINTS` (8,192 keys admitted, 8,193 refused with `err:curve.simplify_limit`) and `MAX_RATE_HZ` (1,000 admitted, 1,001 refused with `err:anim.bake_invalid`): in 100 % of cases, zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The bake, reduction, import, frame-plan and rate boundaries are given only by sizes. anim.bake, clip.import_baked and qry:anim.frame_plan run on a document, asset, clip or channel that the text does not name, and "admitted at the gate" is not the same as Ok for anim.bake (the job still runs and the commit can refuse). Which fixture, and which outcome (gate or commit), is each boundary tested on?

#### AC-ANI-054.5 — Name and payload byte limits

- **Criterion:** A name of exactly `MAX_NAME_BYTES` (128), `MAX_STATE_NAME_BYTES` (64), `MAX_LAYER_NAME_BYTES` (64), `MAX_EVENT_NAME_BYTES` (64) and `MAX_CHANNEL_PARAM_BYTES` (64) bytes is admitted, and one byte more is refused with the code of limits.md §1 for that name (`err:clip.invalid_name`, `err:animstate.invalid_name`, `err:anim.invalid_name`, `err:clip.event_name_invalid`, `err:clip.target_invalid`); an event text of exactly 256 bytes is admitted and 257 bytes refused with `err:clip.event_payload_invalid`. Zero differences in 1,000 random cases per limit.
- **Verification:** property
- **Class:** exact
- **Formal:** ? "A name of exactly N bytes is admitted" presumes that a random string of that length is a valid name. The name grammar (which bytes are allowed) is not given in this criterion, so a random string may be refused for its characters rather than its length. Should the 1,000 random cases draw only grammar-valid names of exactly N bytes, and where is the grammar stated?

#### AC-ANI-054.6 — Speed, driver, tolerance, onion and retarget limits

- **Criterion:** Speed at `MIN_SPEED_PERMILLE` (1) and `MAX_SPEED_PERMILLE` (8,000) is admitted and 0 or 8,001 refused (`err:anim.speed_invalid` for playback and layers, `err:animstate.speed_invalid` for states); `MAX_PROCEDURAL_FREQUENCY_HZ` (1,000), `MAX_NOISE_OCTAVES` (6) and `MAX_PROCEDURAL_MAGNITUDE` (1,000,000) are admitted at the bound and refused one above with `err:clip.driver_invalid`; `MAX_TOLERANCE` (1,000,000) is admitted for `curve.simplify` (`err:curve.tolerance_invalid` above it) and for `anim.bake` (`err:anim.bake_invalid` above it); `MAX_ONION_GHOSTS_PER_SIDE` (8) is admitted and 9 refused with `err:anim.onion_spec_invalid`; `MAX_RETARGET_SCALE` (1,000,000) is admitted and one above refused with `err:clip.target_invalid`. Zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The speed, driver, tolerance, onion and retarget boundaries run playback, layer, procedural, bake, onion and retarget commands on fixtures the text does not describe, and "admitted" is not defined (Ok, or a successful result without a named error). Which command and fixture is each boundary tested on, and what result counts as admitted?

#### AC-ANI-054.7 — Caps are applied, not reported

- **Criterion:** A tick that would fire more than `MAX_EVENTS_FIRED_PER_TICK` (65,536) events stops the playhead at the 65,536th firing and fires no further event in that tick; a late tick of `now' − last_tick` = 5,000 ms advances by `MAX_TICK_ADVANCE_MS` (1,000 ms) × speed only. Neither case returns an error. `PLAYBACK_WAKE_MS` is 16 ms (time.md §8). Zero differences in 1,000 random ticks.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The caps need a playback state the text does not describe: a tick that would fire more than 65,536 events requires a clip with at least that many firings in one tick, and the late tick requires a last tick 5,000 ms before now. Which clip and playback state are meant, and does "stops the playhead at the 65,536th firing" compare the playhead time of that firing, or the count of firings applied?
