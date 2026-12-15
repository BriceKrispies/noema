# ANI interfaces

Owner: ANI. This file lists what ANI needs from other areas (Consumes), what ANI provides (Provides), and contract issues.
It does not specify other areas' types; those are referenced by their owners' names. Owners that have not yet written
their part are named here so that the integration round can check each entry.

## Consumes

| Owner | Identifier or function | What ANI needs |
|---|---|---|
| ARCH | `type:Command`, `type:CommandEnvelope`, `type:CommandError`, `type:ErrorCode`, `type:ErrorDetails`, `type:DetailValue` | Command enum join by variant (`AnimCommand`, `AnimstateCommand`, `ClipCommand`, `KeyCommand`, `CurveCommand`); error model; the `CommandError` details of each code in [errors.md](errors.md) |
| ARCH | `type:Effect::Timer`, `type:TimerRequest` (`WakeAt(Timestamp)`, `Cancel`), the `WakeSource` registry `WAKE_SOURCES` (contracts §9.2 row; ADR-0116, ADR-0149) | ANI supplies one `WakeSource`, `name: "anim"`, whose `next_wake` is `anim_next_wake(&AppState)` (time.md §8). ANI emits no `Effect::Timer`: `anim.play`, `anim.pause` and `anim.stop` change `SessionState.animation` only, and ARCH's `finalise` emits `WakeAt` or `Cancel` (ADR-0149 §2 and §3) |
| ARCH | `Command::App(Tick { now })` delivery, `TICK_SUBSCRIBERS` and `DomainEvent::TimerFired` | ANI supplies the `TickSubscriber` named `anim`. `cmd:app.tick` dispatches it by name after the keyed timers fire, with the clamped `now` (ADR-0149 §4; time.md §8). Its `anim_on_tick` applies time.md §5.1 to each playing playback in document-id order and reads and writes only `SessionState.animation`. The armed wake is the minimum over the timers and every `WakeSource` contribution, ANI's `anim_next_wake` among them (ADR-0149 §2, state-model.md §2.4) |
| ARCH | `type:SessionState` field `animation` | Stores `OrdMap<Id<Document>, AnimPlayback>` (time.md §4); not undoable, not persisted |
| ARCH | `type:DomainEvent::Owned`, `evt:` table rows | Emits `evt:anim.event_fired` (time.md §9) |
| ARCH | `type:Effect::Emit`, `type:EffectResult` | Event emission; no effect results are used by ANI |
| ARCH | `type:JobKind` variants `AnimBake` (input: canonical bytes of `BakeSpec` and the clip `ContentHash`; output: baked keys per channel) and `CurveSimplify` (input: canonical bytes of the tolerance and the channel keys' hash; output: removed key ids); `type:JobId`; `Effect::Job`; the derived-store landing through `Command::EffectResult` | Bake and key reduction run as jobs and are committed by `anim.bake_commit` and `curve.simplify_commit` (ADR-0664). ARCH owns the variants; ANI owns the input and output types (`BakeOutput`, `SimplifyOutput`) |
| DATA | `type:Id<T>`, `type:Timestamp`, `type:ContentHash`, `type:ComponentKey`, `type:SemanticTag`, `type:ProjectState`, `type:Document`, `type:Asset`, `type:Node` | Identity and reference types; `Id` prefixes `clp_`, `chn_`, `kfr_`, `anl_`, `asm_`, `aev_` (data-model/prefixes.md) |
| DATA | `type:Component::AnimationBinding` slot | Attaches `AnimationBinding` (model.md §1) to the asset root; rule R06 (clip references), R07 (channel targets in the asset), R16 (not used) |
| DATA | `validate.asset`, `validate.document` hooks | Calls ANI's rules R-ANI-01 to R-ANI-14 and warnings R-ANI-W1, R-ANI-W2 (tests.md §2). Referrer rules R-ANI-R1 and R-ANI-R2 are reported by `qry:clip.referrers`, not by validation. Asset deletion calls ANI's `playback_refers_to_asset` check (time.md §4, DEF-DATA-R7-830) |
| DATA | `data-model/references.md` rows | Rows A01 to A13 of [references.md](references.md) §1. Today the file holds only R06 and R07 for ANI; the other rows are requested from DATA (round-11 DATA entry, DEF-ANI-R11-363). A10 follows R06 (references.md §1 note) |
| DATA | `node.not_found`, `asset.not_found`, `node.generated_readonly`, `validate.project_not_open` | Error codes referenced by ANI commands |
| DATA | parameter descriptor of component payloads (`ParamDescriptor`) | Declared value kind (`Scalar`, `Vec3`, `Color`, `Bool`, `Int`), existence of a `ChannelParamName` for `ComponentParameter` (REQ-ANI-004), and for morph weights the declaration `morph:<name>` with kind `Scalar` and range `[0, 1]` (model.md morph weights, ADR-0667) |
| DATA | descendant relation of the node tree | Mask entries with `subtree = true` (blending.md §4) |
| PER | `head_of`, revisions, undo cursors, `document.not_found`, `project.not_found` | One undo step per successful command (clip-commands §1); no-op detection |
| PER | pinned project objects (`ObjectRef` roots) | A `BakedChannels` object referenced by a Recorded driver is a project object that is never evicted while referenced (ADR-0660, references.md A14). Requested: PER keeps such objects in the project store and exposes their keys to ANI's sampling (drivers.md §2.1) |
| PER | `type:Document::clips` | Clips are `OrdMap<Id<Clip>, Clip>` in the document (contracts §3) |
| GEO | `type:Vec3`, `type:Quat`, `type:Transform`, `Transform::lerp` (REQ-GEO-004) | Value types; the shortest-arc slerp rule of curves.md §5 is the same rule |
| GEO | `GEO_EPS_UNIT` = `1e-12` (geometry/tolerances.md) | Tolerance of the Quat key rule (retarget-onion-playback.md §1.1), the same predicate as RIG's pose-rotation check (retarget-locomotion.md §2.1); ANI cites the constant and defines no second name |
| GEO | The transcendental functions `sin`, `cos`, `acos` (`sqrt` is an IEEE operation) | Transcendentals (contracts §10 rule 3; Noema definitions under ADR-0015) |
| GEO | `type:Curve`, `type:Polyline` | Not used by ANI's data; ANI's curves are `AnimCurve` (contract issue CI-ANI-03) |
| RIG | `type:BoneId`, `type:Bone` hierarchy (descendant relation), `type:IkChain`, `type:IkTarget` | Targets `BoneTransform`, `IkTarget`, mask roots; `AfterIk` bakes require that a chain or class 0 to 3 drives the target (drivers.md §3.1) |
| RIG | `type:RetargetMap` with `map_bone`, `map_node`, `map_chain`, `rest_delta`, `scale` | `clip.retarget` (retarget-onion-playback.md §1). `map_chain(source: Id<IkChain>) -> Option<Id<IkChain>>` is requested from RIG with the `None` behaviour of retarget-onion-playback.md §1.2 |
| RIG | `rest_value(skeleton, bone) -> Option<BonePose>` (retarget-locomotion.md §1.4) | Rest map `Rest(asset)`. ANI adopts RIG's signature unchanged; `skeleton` is the binding asset's skeleton read from ANI state, and `bone` comes from a `BoneTransform` target (blending.md §7; rulings-r1 R6.8, CI-RIG-06) |
| RIG | `solve_ik(skeleton, pose) -> Result<SolvedPose, RigError>` (transform-fk.md §5) | IK post-process (class 4). ANI adopts RIG's signature unchanged, with `pose` built from the output of classes 0 to 3 (blending.md §8); RIG writes no keys; a RIG error is `err:anim.ik_failed` |
| RIG | Retarget translation rule of retarget-locomotion.md §2.1 (`t_d = scale · rotate(conj(δ), t_s)`) | ANI adopts it for `BoneTransform` `Translation` (retarget-onion-playback.md §1.1; rulings-r1 R6.8). `BonePose` has no scale, so no bone scale channel exists (model.md `BonePart`) |
| RIG | `type:Pose`, pose application | Consumes `AnimOutput` to build the transient pose |
| ASE | `type:Sprite`, `type:Frame` (`duration_ms`, `frame_order`), `type:Layer`, `type:Tag` (`from`, `to`, `direction`, `repeat`), and `type:TagDirection` (owner ASE, `editor/pixel-editor/structure/types.md` §9; four variants, the Tags chunk codes) | Sprite-frame channels, tag expansion (drivers.md §5), layer property targets. ANI cites `type:TagDirection` for the direction of a tag and defines no direction type of its own |
| ASE | `frame.create`, `cel.*` commands | Caller-side use of `qry:anim.frame_plan` (queries.md §4); ANI does not create frames |
| ASE | `Sprite::onion` (`OnionSettings`) | Frame-based onion settings are ASE's; ANI's skeletal onion is separate (retarget-onion-playback.md §2) |
| ART | `type:Material` and its parameter descriptors | `MaterialParameter` targets; the descriptor kinds |
| SYN | `type:GeneratorInstance` and its parameter descriptors; `GenNodeKey` | `GeneratorParameter` targets; generated-node presence for R-ANI-W2 (references.md §2) |
| PHY | `type:BakedChannels` (`ContentHash`), `BakedChannel` (PHY's name; ANI consumes it by this name and defines its own element type as `BakedClipChannel`, drivers.md §3.4, DEF-ANI-R11-364), `BakeTarget`, `BakedProperty`, `BakedKey` (`time_us: i64`, `value: BakedValue`) (recording-modes.md §4.2) | Recorded drivers (drivers.md §2) read the keys of one baked channel, addressed by its target and property; physics layers (drivers.md §6). Requested by ADR-0660 (DEF-PHY-R3-440): a command or effect by which a `BakedChannels` object enters the project store as a pinned object (PHY namespace `sim`); until it exists `clip.set_driver` refuses with `err:anim.recording_not_pinned` |
| PHY | `type:BakedChannels` (ADR-0608): its `BakedChannel` keys (`BakeTarget`, `BakedProperty`, `BakedKey` with integer `time_us`, `BakedValue`) | `clip.import_baked` (clip-commands §3) and Recorded drivers: each binding or driver names one baked channel and component values |
| PHY | `BakeSelection`, the bake command `sim.bake` | Not consumed by ANI. ANI defines no track namespace; baked channels target node and bone channels only (physics/_interfaces.md item 8) |
| ARCH | `type:SessionState.animation` (session-wide field, rulings-r1 R4.1) | Holds `OrdMap<Id<Document>, AnimPlayback>` (time.md §4); not undoable, not persisted; CI-ANI-05 resolved |
| ARCH | `Command::App(Tick { now })` (rulings-r1 R2.5) | ANI's `on_tick` is pure over the playback and `now`; the core, not an adapter, performs the conversion (time.md §5.1). The late-tick cap and firing bound are ADR-0668 |
| REN | `ViewSpec` | Not consumed by ANI in this revision; REN renders frame plans through its own job |
| RIG | `BoneConstraint`, `SpriteMesh`, `Slot` and `SkinSet` ids (`rigging/constraints.md`, `mesh2d.md`, `outfits.md`) | Targets `ConstraintInfluence` and `SlotAttachment`; mesh and outfit evaluation inside the unified timeline (WG-6849; ADR-1300, ADR-1306 to ADR-1308) |
| REN | `RenderBinding`, `qry:render.cache_status`, `cmd:render.canonical` | Pixel bake (pixel-bake.md): requested additions `FrameTimeMap` and `accepted_sources` (requests file, ADR-1304) |
| EDIT | `PixelEdit` tier-4 overrides, reconciliation | Manual pixel corrections of a bake; no change to EDIT rules (ADR-1304) |
| ASE | derived layer, `StepUnit`, frame and cel commands | One derived layer per sprite; paint advance sends frame and cel commands (ADR-1305); requested `StepUnit` additions Marker and Event |
| PER | pin table (ADR-0875) | Timelapse revision pins (requested; ADR-1305) |
| UI | `ui:control.timeline.dopesheet_view`, `anim_graph_tools`, `anim_motion_paths`, `anim_audio`, `anim_bake`, `anim_paint`, `anim_timelapse`, `anim_state_graph` | Surfaces of the commands added by WG-6849; panel kinds requested of UI shell |
| SEC | capability policy | Playback and session commands need no capability; their `now` is host input in the payload (time.md §8) |
| UI | `ui:panel.timeline`, `ui:panel.properties`, `ui:panel.viewport` | Surfaces of the commands; UI owns the panels and their interaction tests (REQ-ANI-053) |
| MCP | generated tool names (ADR-0010) and the registry rule | Tool names in `Surfaces` (`clip_create`, `key_insert`, `anim_play`, ...) |
| AUTO | CLI names | CLI forms in `Surfaces` (`eidovra clip create`, ...) |
| PERF | reference machine for `anim.evaluate`, step cost budget | REQ-ANI-040 (AC-ANI-040.1) |
| VER | conformance harness, replay harness, perf-regression harness | Methods of tests.md §1 |
| EXP | consumer of evaluated animations | Export of clips goes through `qry:clip.get`, `qry:anim.evaluate` and `anim.bake`; EXP defines the export formats |
| SCN | scenario `Creature synthesis` (walking test), `Interactive vegetation` (wind), `Traditional pixel art` (frame animation, onion) | ANI provides the behaviour; SCN owns the scenario steps |

## Provides

| Consumer | ANI identifier | What is provided |
|---|---|---|
| All areas | `type:Clip`, `type:Channel`, `type:ChannelTarget`, `type:ChannelDriver`, `type:Keyframe`, `type:AnimCurve`, `type:TangentMode`, `type:AnimEvent`, `type:TimeUs`, `type:AnimationBinding`, `type:AnimLayer`, `type:AnimStateMachine`, `type:ChannelValue` | Data model (model.md, blending.md §10, state-machine.md) |
| DATA, PER | `type:AnimationBinding` as the `Component::AnimationBinding` payload | DATA's component enum joins this type by variant |
| ARCH | `type:AnimCommand`, `type:AnimstateCommand`, `type:ClipCommand`, `type:KeyCommand`, `type:CurveCommand` | Payload enums (clip-commands.md §2, anim-commands.md §2) |
| ARCH | `type:AnimPlayback`, `type:PlaybackTarget`, `type:PlaybackState`, `anim_on_tick` (the `anim` `TickSubscriber`), `anim_next_wake` (the `anim` `WakeSource`) | Session playback (time.md §4 to §5, §8). ANI is the keeper of `type:PlaybackState` (rulings-r1 R8); ASE references it (`editor/pixel-editor/timeline/playback.md`) and defines no `PlaybackState` of its own |
| ARCH | `anim_on_tick` (the `anim` `TickSubscriber`, ADR-0149 §4) | Dispatched by name by `cmd:app.tick`; time.md §8 |
| ARCH, UI | `type:MachineRuntime`, `MachineRuntime::initial`, `state_time` (state-machine.md §1) | Machine runtime of the base machine (ADR-0666); the initial value of a playback's runtime |
| ARCH | `type:BakeOutput`, `type:BakedClipChannel`, `type:SimplifyOutput` | Job output types of `AnimBake` and `CurveSimplify` (ADR-0664), stored in the derived store |
| RIG, REN, EXP, UI | `type:AnimOutput`, `evaluate(document, target, time, runtime) -> Result<AnimOutput, AnimError>` (qry:anim.evaluate) | Evaluated targets, classes 0 to 3 (queries.md §1, §2) |
| RIG, EXP, UI | `type:AnimSolvedPose`, `qry:anim.solved_pose` | Evaluated targets after the IK post-process: `output` and the solved `bones` (queries.md §1, §2; blending.md §8, DEF-ANI-R11-360) |
| UI, MCP | `qry:clip.list`, `qry:clip.get`, `qry:clip.referrers`, `qry:key.list`, `qry:curve.value`, `qry:curve.samples`, `qry:anim.playback`, `qry:anim.onion`, `qry:anim.events`, `qry:animstate.describe`, `qry:anim.frame_plan` | Queries (queries.md) |
| EXP | `anim.bake` and `anim.bake_commit` (cmd), `BakeSpec`, `BakeStage::AfterIk` | Conversion of procedural and recorded channels to keys for engine export (drivers.md §3, ADR-0664) |
| DATA | validation rules R-ANI-01 to R-ANI-14, R-ANI-W1, R-ANI-W2 | tests.md §2 |
| DATA | reference rows A01 to A13 | references.md §1 |
| PER | reference row A14 (pinned `BakedChannels` objects) | references.md §1 |
| VER | TEST-ANI-001 to TEST-ANI-051 | tests.md §1 |
| UI | `OnionSpec`, `OnionPose`, `opacity_permille` | Skeletal onion data (retarget-onion-playback.md §2) |
| ARCH | `evt:anim.event_fired` | Event vocabulary (time.md §9) |

## Contract issues

| ID | Contract | Issue | ANI position |
|---|---|---|---|
| CI-ANI-01 | contracts §8 | §8 states that a timestamp never changes a result. Playback advances the playhead from tick times, so the playhead (session state) depends on ticks. | ANI follows §8 for every result: `evaluate` depends on the playhead value, not on the wall clock. The rule that the playhead is a function of the tick sequence is stated in time.md REQ-ANI-014. Resolved by rulings-r1 R2.5: contracts §8 is amended, and session playback state is exempt from the "never changes a result" rule (time.md REQ-ANI-014). |
| CI-ANI-02 | `data-model/prefixes.md` row `crv` (AnimCurve) | `AnimCurve` is a value embedded in `Keyframe` (model.md §1), not an identified entity; the `crv` prefix is unused. | Resolved by rulings-r1 R3.5: DATA marks `crv` as not allocated. ANI does not use the prefix. |
| CI-ANI-03 | contracts §9.2 | §9.2 lists `Clip`, `Channel`, `ChannelTarget`, `Keyframe`, `AnimCurve`, `AnimLayer`, `AnimStateMachine`, `AnimEvent`, `TimeUs` for ANI, but not `AnimationBinding` (which DATA's components.md assigns to ANI) and not `AnimPlayback`. | ANI defines `AnimationBinding` and `AnimPlayback` as ANI types. Closed by ADR-0017 (section 9.2 amendment), which adds both to the ANI row of contracts §9.2. |
| CI-ANI-04 | contracts §4 and ARCH `TimerRequest` | A single armed wake (ARCH) is shared by timers and playbacks. | Closed by ADR-0149 (wakes are owner-named `WakeSource` contributions; the armed wake is their minimum; owners withdraw by changing state; no `Cancel` for another owner). ANI supplies `anim_next_wake` as the `anim` contribution and emits no `TimerRequest` from `anim.play`, `anim.pause` or `anim.stop` (time.md §8, ADR-0149 §3). ANI also supplies the `anim` `TickSubscriber` (ADR-0149 §4). ADR-0135 concerns crate placement and is not a wake decision. |
| CI-ANI-05 | contracts §3 (layers table) | Session state holds "active jobs, agent sessions" but no playback; the playback needs a session field. | Closed by ADR-0149 §5 with rulings-r1 R4.1: `SessionState.animation` holds the `AnimPlayback` entries per document, read and written by the `anim` `TickSubscriber` and `anim_next_wake` (time.md §4, §8). ARCH adds the session-wide `animation` field. |
| CI-ANI-06 | contracts §9.1 | `err:`/`cmd:` namespaces `clip`, `key`, `curve`, `anim`, `animstate` are all ANI's; no conflict found. | none |
| CI-ANI-07 | contracts §3 (derived layer) and §14 | §3 lists recorded simulation runs as derived data, and §14 says expensive work runs as jobs. ANI needs recorded sources to be pinned project objects (ADR-0660), and it runs bake and key reduction as jobs with separate commit commands (ADR-0664). | ANI follows ADR-0660 and ADR-0664. Resolved: the `AnimBake` and `CurveSimplify` job kinds are fixed by rulings-r1 R2.7, their payloads hold by-value input (drivers.md §3.3, curves.md §6.1), and contracts §3 now states that a derived object referenced by project data is project data, pinned while referenced (ADR-0017, section 3 amendment; drivers.md §2.1). |
| CI-ANI-08 | contracts §8 | Machine runtime advances with the playhead, which depends on ticks (see CI-ANI-01). The base machine is the only stepped machine (ADR-0666). | Resolved with CI-ANI-01 by rulings-r1 R2.5. |

## Platform, security and testing of interfaces

ANI interfaces are plain data and pure functions. The only effect ANI produces is `Effect::Emit` (time.md §9); wakes reach the runtime through the `anim` `WakeSource`, and ticks reach ANI through the `anim` `TickSubscriber` (time.md §8, ADR-0149). No
interface reads the clock, the file system, the network or a random source; seeds enter as data (`NoiseParams::seed`).
The playback `now` input is data supplied by the host. Platform differences do not enter ANI; bit-identical results are
required on native and wasm32 (REQ-ANI-017).
