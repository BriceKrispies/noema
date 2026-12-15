# Animation systems (ANI)

Owner: ANI. Area code `ANI`, identifier range `REQ-ANI-001..999`, ADR ranges `0650–0699` and `1300–1349` (the second added by the expansion of 2026-12-12), crate `eidovra-anim`
(`architecture/crate-graph.md`; emitted by Noema from definitions, ADR-0015). Command and query namespaces: `anim`, `clip`, `key`, `curve`, `animstate`
(contracts §9.1). Brief sections 10 (articulation, IK, retargeting), 11 (physics recording, which ANI reads) and 12 (animation) and
21 (reference scenarios that exercise animation).

## Files

| File | Contents |
|---|---|
| [model.md](model.md) | Clip, Channel, ChannelTarget, ChannelDriver, Keyframe, AnimCurve, TangentMode, AnimEvent, AnimationBinding; REQ-ANI-001 to REQ-ANI-009; INV-ANI-001 to INV-ANI-006 |
| [time.md](time.md) | TimeUs, loop mapping, sampling, playback state, ticks, events, stepping, scrubbing; REQ-ANI-010 to REQ-ANI-017 |
| [playback-acceptance.md](playback-acceptance.md) | Playback acceptance criteria added in round 7 (AC-ANI-013.5 to 013.7, AC-ANI-014.4) for REQ-ANI-013 and REQ-ANI-014 |
| [curves.md](curves.md) | Segment kinds, Bezier time solve, derived tangents, slerp, key reduction; REQ-ANI-018 to REQ-ANI-025 |
| [blending.md](blending.md) | Five-class pipeline, Override and Additive blends, masks, conflict rule, rest values, IK boundary, layer types; REQ-ANI-026 to REQ-ANI-033; INV-ANI-007, INV-ANI-008 |
| [state-machine.md](state-machine.md) | AnimStateMachine, parameters, transition selection, exit rules, triggers, crossfades; REQ-ANI-034 to REQ-ANI-040; INV-ANI-011 to INV-ANI-013 |
| [drivers.md](drivers.md) | Procedural drivers, physics-recorded drivers, baking, pose keying, sprite tags to clips; REQ-ANI-041 to REQ-ANI-046; INV-ANI-014, INV-ANI-015 |
| [retarget-onion-playback.md](retarget-onion-playback.md) | Retargeting hook, skeletal onion data, playback surfaces; REQ-ANI-049 to REQ-ANI-053; INV-ANI-016, INV-ANI-017 |
| [clip-commands.md](clip-commands.md) | `clip.*`, `key.*`, `curve.*` commands with payloads, errors, undo, surfaces |
| [anim-commands.md](anim-commands.md) | `anim.*` and `animstate.*` commands |
| [queries.md](queries.md) | Result types and `qry:` definitions |
| [errors.md](errors.md) | Every `err:` code with its meaning and details |
| [limits.md](limits.md) | Every numeric bound; REQ-ANI-054 (every enforced limit at its boundary) |
| [references.md](references.md) | Reference fields with policies, generated-node rule, external facts |
| [tests.md](tests.md) | TEST-ANI-001 to TEST-ANI-051 and the validation rules R-ANI |
| [unified-timeline.md](unified-timeline.md) | Frame sources, clip instances, layer-transform, effect-parameter, slot and constraint channels; REQ-ANI-100 to REQ-ANI-102; INV-ANI-018 (ADR-1300) |
| [easing-tweening.md](easing-tweening.md) | Easing presets, tweening, key defaults, auto-key; REQ-ANI-110 to REQ-ANI-113; INV-ANI-019 (ADR-1301) |
| [motion-paths.md](motion-paths.md) | Derived motion paths and their editing; REQ-ANI-115, REQ-ANI-116 (ADR-1302) |
| [markers-audio.md](markers-audio.md) | Markers, audio tracks, waveforms, sync and scrubbing; REQ-ANI-120 to REQ-ANI-124 (ADR-1303) |
| [pixel-bake.md](pixel-bake.md) | Bake to pixel frames and manual correction survival; REQ-ANI-130 to REQ-ANI-135 (ADR-1304) |
| [paint-timelapse.md](paint-timelapse.md) | Paint advance and timelapse; REQ-ANI-140 to REQ-ANI-143 (ADR-1305) |
| [state-graph.md](state-graph.md) | State graph layout and simulation; REQ-ANI-146, REQ-ANI-147; INV-ANI-020 (ADR-1309) |
| [_interfaces.md](_interfaces.md) | Consumes, Provides, contract issues CI-ANI-01 to CI-ANI-06 |
| [../decisions/ADR-0650.md](../decisions/ADR-0650.md) to ADR-0668 | Decisions of this area. ADR-0660 to ADR-0667 were added by the round-1 review; ADR-0661, ADR-0662 and ADR-0666 supersede clauses of ADR-0658, ADR-0653 and ADR-0656 (the coordinator records their status). ADR-0668 refines ADR-0657 (late-tick cap and per-tick firing bound) |

## Terms

- **Clip** (`term:clip`): A finite, named timeline of channels and events, stored in a document and referenced by bindings, layers and states.
- **Channel** (`term:channel`): One animated property of a clip: one target and one driver (keys, a procedural function or a recorded physics track).
- **Channel target** (`term:channel-target`): The typed path to an animatable property (a node or bone transform, a component, sprite frame, material, generator parameter or IK target).
- **Keyframe** (`term:keyframe`): A value at a clip time with the rule for the segment that follows it.
- **Playhead** (`term:playhead`): The playback position of one document, in microseconds, held in session state and advanced only by commands and ticks.
- **Anim layer** (`term:anim-layer`): An ordered source of values in an asset's binding that blends over the base machine and the earlier layers.
- **Animation state machine** (`term:anim-state-machine`): A set of states playing clips, with transitions gated by parameter conditions and exit rules, evaluated by discrete steps.
- **Animation pipeline** (`term:anim-pipeline`): The fixed five-class order in which an asset's animation sources are combined into one output per target (state machine, clip layers, procedural layers, physics layers, IK post-process).

## 1. Purpose

ANI defines how every kind of animation is represented, sampled, combined and edited: frame-by-frame sprite animation, skeletal
and node transforms, keyframes, procedural functions, physics-recorded motion, morph and parameter tracks, and state machines.
It defines the rules that make an animation inspectable, editable, reproducible and exportable (brief §12).

## 2. Scope

In scope: the clip data model; sampling of time and values; curves and tangents; layers, masks and blend rules; state machines
and their deterministic step; procedural and recorded drivers; baking and pose keying; sprite-tag clips; retargeting hook;
skeletal onion data; playback state and its commands; the `anim`, `clip`, `key`, `curve` and `animstate` commands and queries.

Out of scope: bone and skeleton semantics, IK solving and skinning (RIG); physics simulation and recording (PHY); sprite pixel
editing (PXL); canonical rendering (REN); export formats (EXP); the panels and their layout (UI).

## 3. Responsibilities

- Define the clip, channel, target, driver, key, curve, layer and machine data.
- Evaluate an asset's animation at a time, with the class order and blend rules of the pipeline.
- Provide the commands and queries that create, edit, bake, record, play and inspect animation, each with undo behaviour.
- Own the validation rules for animation data (R-ANI-*), and the reference policies for the fields ANI adds.
- Own the playback session state and the rule by which ticks advance it.

## 4. Explicit non-responsibilities

- ANI does not solve IK, skin meshes or compute bind poses: RIG does. ANI calls RIG's solve as class 4 and receives rest values.
- ANI does not simulate physics or write recordings: PHY does. ANI reads recorded tracks and bakes them.
- ANI does not render frames or write pixels: REN and PXL do. `qry:anim.frame_plan` gives the schedule only.
- ANI does not draw onion skins or panels: UI does. ANI supplies the data.
- ANI does not define export file formats: EXP does.

## 5. Dependencies

Consumed interfaces are listed in [_interfaces.md](_interfaces.md) "Consumes": ARCH (commands, effects, timers, session, events),
DATA (ids, asset and node model, component slot, validation hooks, reference table), PER (undo and revisions), GEO (vectors,
quaternions, transform lerp, transcendentals), RIG (bones, IK chains, retarget map, rest values, IK solve), PXL (sprites,
frames, layers, tags), ART (materials), SYN (generator parameters), PHY (recordings), UI, MCP, AUTO, VER and PERF.

## 6. Data structures

[model.md](model.md) §1 (clip, channel, target, driver, keyframe, curve, tangent, event, binding); [blending.md](blending.md) §10
(layers); [state-machine.md](state-machine.md) §1 (machines, states, transitions, runtime); [drivers.md](drivers.md) §1 and §2
(procedural and recorded drivers, bake specification); [queries.md](queries.md) §1 (sampled output, summaries, frame plan);
[time.md](time.md) §4 (playback).

The Rust blocks of this area give the shape of the code that Noema emits from the owner's definitions (ADR-0015). Where a
block and a prose rule differ, the prose rule and its acceptance criteria govern, and the block is corrected in the same change.

## 7. Public interfaces

Commands: [clip-commands.md](clip-commands.md) (`clip.*`, `key.*`, `curve.*`), [anim-commands.md](anim-commands.md) (`anim.*`,
`animstate.*`), 48 in total. Queries: [queries.md](queries.md), 12 in total. Pure functions: `evaluate` (the `qry:anim.evaluate`
body), `local_time`, `sample`, `on_tick`, `next_wake`, `step` of a machine. Each command has MCP and CLI surfaces generated from the
registry (ADR-0010).

## 8. Functional transformations

- Commands transform a clip, a binding or a machine value into the next value (clip-commands.md §1 gates and algorithms).
- Evaluation transforms (document, target, time, runtime) into `AnimOutput` through the pipeline (blending.md §1).
- Ticks transform the playback session by the rule of time.md §5.1.
- Baking transforms drivers into keys (drivers.md §3); tag expansion transforms PXL tags into clips (drivers.md §5).

## 9. Algorithms

| Algorithm | Where |
|---|---|
| Loop mapping `local_time` | time.md §2 |
| Layer time `floor(p × speed / 1000) + offset` | time.md §3.1 |
| Keyed sampling with hold | time.md §3.3 |
| Bezier time solve (Newton then bisection, `EPS_X = 1e-7` µs) | curves.md §2.2 |
| Derived tangents (Auto, Flat, Linear) | curves.md §3 |
| Quaternion slerp, shortest arc, nlerp fallback | curves.md §5 |
| Key reduction (Ramer–Douglas–Peucker, explicit stack) | curves.md §6 |
| Layer blend (Override, Additive), mask last-match | blending.md §2 to §4 |
| Machine step (state time, one transition, triggers, fades) | state-machine.md §4 to §6 |
| Procedural sine and fractal gradient noise | drivers.md §1.1 |
| Recorded sample interpolation | drivers.md §2.1 |
| Bake sample times | drivers.md §3.2 |
| Tag sequence expansion | drivers.md §5.1 |
| Retarget value rules | retarget-onion-playback.md §1.1 |

## 10. State transitions

- Playback: `Stopped → Playing` (play), `Playing → Paused` (pause), `Paused → Playing` (play), any → `Stopped` (stop, or a Once clip
  reaching its end, which also sets `finished`), with the playhead rules of time.md §5.1 and §6.
- Machine runtime: step (state time advances; at most one transition chosen; fade created or completed), trigger consumption
  (state-machine.md §4, §5).
- Document state: each command maps one valid value to one valid value (clip-commands.md §1, rule 8).

## 11. Mathematical semantics

Clip time and playhead are integers in microseconds. Sampled values are `f64` (or quaternions), computed by the formulas of
curves.md §2 to §5, blending.md §2 and §3, and drivers.md §1.1 and §2.1. Only `+ − × ÷`, `sqrt` and the transcendental functions of contracts §10 rule 3
are used, with the evaluation order of curves.md §7, so results are bit-identical across platforms.

## 12. Invariants

INV-ANI-001 (clip identity and bounds), INV-ANI-002 (unique enabled targets), INV-ANI-003 (keys strictly ordered), INV-ANI-004 (keys
match target kind), INV-ANI-005 (value kind canonical), INV-ANI-006 (tangents inert unless Bezier touches the key), INV-ANI-007
(evaluation is a fold over the pipeline), INV-ANI-008 (effective weights in range), INV-ANI-011 (entry is a state), INV-ANI-012
(parameter values have their kind), INV-ANI-013 (transitions reference states), INV-ANI-014 (baked keys reproduce the driver at
sample times), INV-ANI-015 (tag clips reproduce PXL timing), INV-ANI-016 (retarget preserves kinds), INV-ANI-017 (onion poses in range).

## 13. Error behaviour

Every error is a typed value with a stable code from [errors.md](errors.md). A refused command leaves the state unchanged. Evaluation
never panics: a missing rest value, recording or target returns its code. Non-finite numbers are refused at ingestion (REQ-ANI-025).

## 14. Edge cases

- A channel with no keys is inactive: it contributes no value and no error (curves.md; time.md §3.3).
- A key at the clip duration is reached only by interpolation in Loop and PingPong; in Once it holds the end value.
- A Bezier segment whose stored handles cross is clamped at evaluation (curves.md §2.1); command ingestion refuses handles
  outside their bounds (`err:curve.handle_out_of_range`).
- A tag with one frame in PingPong is one frame (drivers.md §5.1).
- A noise driver with frequency 0 is constant (drivers.md §1.1).
- A tick with `now` before the last tick advances by zero (time.md §5.1).
- A playhead that would exceed `MAX_PLAYHEAD_US` stops playback at the limit.
- Retargeting two source channels to one destination target is refused under both policies (retarget-onion-playback.md §1.2).
- Deleting a clip still referenced by a layer or state is refused with its referrers (references.md §1, A10).
- A machine whose transition has `AtTime(t)` beyond the source clip duration is refused (`err:animstate.exit_time_invalid`).

## 15. Resource constraints

All numbers are in [limits.md](limits.md). The largest work items are bounded: key reduction at 8,192 keys (`O(n²)` worst case,
33,542,145 evaluations, curves.md §6.2), bake at `MAX_REDUCE_SAMPLES` (8,192) samples per channel with reduction and at
1,000,000 samples per channel without it (the gate; limits.md §5 gives the largest admitted requests), machine step at 16,384
condition comparisons, and at most 16 onion poses per query.

## 16. Platform considerations

Evaluation is bit-identical on native x86-64, native aarch64 and wasm32 (REQ-ANI-017), because it uses only the operations and
functions of contracts §10. ANI's evaluation is `f64` domain evaluation, which contracts §13 and ADR-0016 place before the
canonical pixel pipeline's quantization boundary. ANI defines no stage after that boundary; its integer outputs (sprite opacity
`Int`, onion `opacity_permille`) are integers by construction, so they already agree exactly between the CPU and GPU paths. Playback wake timing depends on the host's timers (a browser may deliver ticks late). Late ticks change
how far the playhead moves in one tick, not the values at any playhead, so every result is still a function of the playhead.

## 17. Security considerations

Playback and runtime commands need no capability; they change only session state. Imported clips and states are data: every count
and range in [limits.md](limits.md) is enforced at decoding as well as at command ingestion, so a hostile file cannot exceed the
limits. Noise drivers take a seed as data and read no ambient randomness. No ANI interface reads a file, the network or the clock
(the playback `now` is supplied as data in the command payload).

## 18. Interaction behaviour

Each user control is bound to a command (the `Surfaces` fields of [clip-commands.md](clip-commands.md) and
[anim-commands.md](anim-commands.md)) in the timeline (`ui:panel.timeline`), the properties panel (`ui:panel.properties`) and the viewport
(`ui:panel.viewport`). Scrubbing issues `anim.seek`; playing issues `anim.play` and `anim.pause`. Events are not fired by scrubbing
(REQ-ANI-015). The keyboard shortcuts of these controls are UI's (`frontend/`).

## 19. Testing requirements

[tests.md](tests.md) lists TEST-ANI-001 to TEST-ANI-051 with their verification methods and the acceptance criteria they verify.
Cross-platform identity (TEST-ANI-017) and perf-regression (TEST-ANI-038) run on the coordinator's round, not per change.

## 20. Acceptance criteria

Every REQ-ANI-NNN in this area has one or more `AC-ANI-NNN.n` criteria with a verification method and a class (identifiers.md §4). The
requirement index is generated by `tools/specval.py` into `traceability/requirements-index.md`.

## Platform and reference-scenario notes

The reference scenarios of brief §21 that exercise animation are: creature synthesis (walking test on the base state machine, clip
layers, IK targets, and baking to keys for engine export), traditional pixel art (`clip.create_from_tag`, the frame plan, and playback),
and the autonomous MCP workflow (playback and evaluation queries). The scenario steps are owned by the reference-scenarios area.
