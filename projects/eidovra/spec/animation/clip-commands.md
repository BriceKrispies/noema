# Commands: clip, key, curve

Owner: ANI. Subsystem index: [index.md](index.md). Shared rules are in §1; the command enum shape follows
`architecture/commands.md` §1 (the `ClipCommand`, `KeyCommand` and `CurveCommand` payload enums are owned by ANI and joined into
`Command` by variant). Commands for layers, bindings, playback and state machines are in [anim-commands.md](anim-commands.md).
Queries are in [queries.md](queries.md). Errors are in [errors.md](errors.md).

## 1. Shared rules

Every mutating command in this file applies these gates, in order, inside the pure transition (the DATA operations rules,
`data-model/operations.md` §1, apply unchanged):

1. **Project gate.** `project` is in `open_projects`; else `err:validate.project_not_open`. Unknown project: `err:project.not_found` (PER).
2. **Document gate.** `document` is in the project; else `err:document.not_found` (PER).
3. **Clip lookup.** `clip` is in `document.clips`; else `err:clip.not_found`.
4. **Channel and key lookup.** `channel` is in the clip; else `err:clip.channel_not_found`. A key command on a channel whose driver is not `Keys` returns `err:key.driver_not_keys`, tested before the key lookup (a key cannot be looked up in a channel that holds none). `key` is in the channel's `Keys` vector; else `err:key.not_found`.
5. **Payload ingestion.** Names pass the grammar of model.md §1 (never silently changed); numbers are finite; time values are in range.
6. **Algorithm.** Builds the new clip value from the old one; only values the transition constructs are mutated.
7. **Validation.** The clip is re-validated with the rules of [tests.md](tests.md) §2 (`R-ANI-*`). A violation the command did not catch is a defect and returns the matching code with the state unchanged.
8. **Result.** New state, the command result and, on success, the effect list `[]` (one history entry, last). A no-op (new value equal to old) returns `Ok` with an empty effect list: nothing changes, so no history entry is appended and no revision is recorded.

Every payload is a struct with `#[serde(deny_unknown_fields)]` and no defaults (ARCH rules J3, J4). Ids are typed `Id<T>`.

Undo: every command in this file changes a document and is one undo step (PER: one revision per successful top-level
command). A `txn.apply` of several commands is one step.

## 2. Payload enums

### type:ClipCommand — Payload enum of the `clip` namespace

- **Owner:** ANI

```rust
pub enum ClipCommand {
    Create         { project: Id<Project>, document: Id<Document>, name: ClipName, duration: TimeUs, loop_mode: LoopMode },
    Delete         { project: Id<Project>, document: Id<Document>, clip: Id<Clip> },
    Rename         { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ClipName },
    SetTiming      { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, duration: TimeUs, loop_mode: LoopMode, additive_ref: TimeUs },
    AddChannel     { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ChannelName, target: ChannelTarget },
    RemoveChannel  { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, confirm_lose: u32 },
    SetChannelEnabled { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, enabled: bool },
    SetDriver      { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, driver: DriverSpec },
    AddEvent       { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, time: TimeUs, name: EventName, payload: EventPayload },
    RemoveEvent    { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, event: Id<AnimEvent> },
    SetEvent       { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, event: Id<AnimEvent>, time: TimeUs, name: EventName, payload: EventPayload },
    CreateFromTag  { project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag>, name: ClipName },
    Retarget       { project: Id<Project>, document: Id<Document>, source_clip: Id<Clip>, map: RetargetMap, destination: Id<Asset>, unmapped: UnmappedPolicy, name: ClipName },
    Duplicate      { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ClipName },
    ImportBaked    { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, source: ContentHash, bindings: Vector<BakedBinding> },
}

pub struct BakedBinding {
    pub target: ChannelTarget,                // the channel to create; its value kind must match the component count below
    pub source_target: BakeTarget,            // PHY: the baked channel of the source (BakedChannels, ADR-0608, recording-modes.md §4.2)
    pub source_property: BakedProperty,       // PHY: Translation or Rotation
    pub components: Vector<u8>,               // 1 component: Scalar; 3: Vec3 (x, y, z); 4: Quat (x, y, z, w); each 0 ..= 3
}

pub enum DriverSpec {
    Keys,                                   // becomes Keys(empty); existing keys are removed
    Procedural(ProceduralDriver),           // drivers.md §1; target kind rules of model.md §1
    Recorded(RecordedDriver),               // drivers.md §2
}

pub enum UnmappedPolicy { Reject, Drop }
```

`DriverSpec::Keys` on a channel that already has keys removes them; the command is then one undo step.

### type:KeyCommand — Payload enum of the `key` namespace

- **Owner:** ANI

```rust
pub enum KeyCommand {
    Insert     { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, time: TimeUs, value: ChannelValue, curve: AnimCurve, tangents: TangentMode },
    Delete     { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe> },
    Move       { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, time: TimeUs },
    SetValue   { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, value: ChannelValue },
    SetCurve   { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, curve: AnimCurve },
}
```

### type:CurveCommand — Payload enum of the `curve` namespace

- **Owner:** ANI

```rust
pub enum CurveCommand {
    SetTangents { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, tangents: TangentMode },
    Simplify    { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, tolerance: f64 },
    SimplifyCommit { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, job: JobId },
    ScaleTime   { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, pivot: TimeUs, factor_permille: u32 },
}
```

## 3. Clip commands

### cmd:clip.create — Create a clip

- **Satisfies:** REQ-ANI-002, REQ-ANI-001
- **Gating:** REQ-ANI-002, REQ-ANI-001, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes, limit.max_clip_duration_us, limit.max_clips_per_document
- **Generator:** gen.ClipCreate
- **Payload:** `ClipCommand::Create` — `{ project: Id<Project>, document: Id<Document>, name: ClipName, duration: TimeUs, loop_mode: LoopMode }`.
- **Result:** `Id<Clip>` of the new clip (`clp_`), with no channels and no events, `additive_ref = 0`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:clip.invalid_name`, `err:clip.duration_invalid`, `err:clip.limit_exceeded` (clips per document, `MAX_CLIPS_PER_DOCUMENT`).
- **Undo:** One step removes the clip. The allocated id counter is not restored (contracts §6.2).
- **Surfaces:** MCP `clip_create`; CLI `eidovra clip create`; UI `ui:panel.timeline` (new clip action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-002` |
| 5 | `Duration < 1 or Duration > limit.max_clip_duration_us` | `err:clip.duration_invalid` | `REQ-ANI-002` |
| 6 | `array.len(clips(document_of(State, Document))) >= limit.max_clips_per_document` | `err:clip.limit_exceeded` | `REQ-ANI-002` |
| 7 | `true` | `ok(clip.created_state(State, Replica, Document, Name, Duration, LoopMode), clip.created_id(State, Replica), [])` | `REQ-ANI-002`, `REQ-ANI-001` |

```noema gen.ClipCreate
def gen.ClipCreate :: u64 -> u64 -> id(project) -> id(document) -> clip_create.
gen.ClipCreate(Seed, Case, Project, Document) :=
    ClipCreate(Project, Document,
        ClipName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.max_name_bytes))),
        rand.range(seed.derive(Seed, "duration"), Case, 1, limit.max_clip_duration_us),
        rand.pick(seed.derive(Seed, "loop_mode"), Case, [Once(), Loop(), PingPong()])).
```

The generator draws valid payloads only: a name of 1 to `limit.max_name_bytes` printable ASCII bytes and a duration in `1..=limit.max_clip_duration_us`; the boundary and refusal cases of AC-ANI-054.1 (duration 0 and 3,600,000,001) are tables of explicit values, not generated. The three loop modes are those of model.md section 1; `str.printable_ascii` is the draw used by `gen.SpriteCreate` (sprite.md). `rand.range` and `rand.pick` are defined in `traceability/mechanical-forms.md` section 7.

Algorithm: gates; name grammar; `1 <= duration <= MAX_CLIP_DURATION_US`; document clip count `< MAX_CLIPS_PER_DOCUMENT`;
`id = alloc_authored::<Clip>(state, replica)`; insert.

### cmd:clip.import_baked — Import a physics bake as keys

- **Satisfies:** REQ-ANI-044, REQ-ANI-042, REQ-ANI-043
- **Gating:** REQ-ANI-044, REQ-ANI-042, REQ-ANI-043, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_import_keys, limit.max_channels_per_clip
- **Payload:** `ClipCommand::ImportBaked` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, source: ContentHash, bindings: Vector<BakedBinding> }`. `source` is the content hash of a `BakedChannels` object of PHY in the project store, pinned while referenced (ADR-0608, ADR-0660, drivers.md §2; the import reads the project store and never the derived store); each binding names one baked channel of the source (`source_target`, `source_property`) and the components of its values that become one channel's keys (`BakedBinding`).
- **Result:** `u32`, the number of keys written.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:anim.recording_unavailable` (the baked source is absent from the project store, or holds no baked channel for the binding's `source_target` and `source_property`); `err:anim.recording_not_pinned` (the baked source is in the project store but not pinned, drivers.md §2); `err:key.time_out_of_range` (a `BakedKey` time outside `0..=duration`, details `time`, `limit`); `err:clip.target_invalid`; `err:clip.driver_kind_mismatch` (component count does not match the target's value kind); `err:clip.duplicate_target` (an existing enabled channel with the same target); `err:key.value_invalid` (a baked Quat failing the Quat key rule of retarget-onion-playback.md §1.1); `err:anim.already_keyed` (details `channel`: a binding's target is held by a channel that already has keys; checked after `err:clip.duplicate_target`); `err:anim.bake_invalid` (reason `component_out_of_range` for a component index outside `0..=3`); `err:key.limit_exceeded` (more than `MAX_IMPORT_KEYS` keys in total over the bindings, or the keys-per-channel and keys-per-clip limits); `err:clip.limit_exceeded` (channels per clip).
- **Undo:** One step removes every created channel and key.
- **Surfaces:** MCP `clip_import_baked`; CLI `eidovra clip import-baked`; UI `ui:panel.timeline` (Import physics bake action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-044` |
| 6 | `(\+ baked.in_project_store(State, Project, Source)) or (\+ baked.has_all_bindings(State, Project, Source, Bindings))` | `err:anim.recording_unavailable` | `REQ-ANI-044` |
| 7 | `\+ baked.pinned(State, Project, Source)` | `err:anim.recording_not_pinned` | `REQ-ANI-044` |
| 8 | `import.key_time_out_of_range(State, Document, Clip, Source, Bindings)` | `err:key.time_out_of_range` | `REQ-ANI-042` |
| 9 | `import.target_invalid(State, Document, Clip, Bindings)` | `err:clip.target_invalid` | `REQ-ANI-042` |
| 10 | `import.kind_mismatch(Bindings)` | `err:clip.driver_kind_mismatch` | `REQ-ANI-042` |
| 11 | `import.duplicate_target(State, Document, Clip, Bindings)` | `err:clip.duplicate_target` | `REQ-ANI-042` |
| 12 | `import.quat_invalid(State, Source, Bindings)` | `err:key.value_invalid` | `REQ-ANI-042` |
| 13 | `import.already_keyed(State, Document, Clip, Bindings)` | `err:anim.already_keyed` | `REQ-ANI-043` |
| 14 | `import.component_out_of_range(Bindings)` | `err:anim.bake_invalid` | `REQ-ANI-043` |
| 15 | `import.key_total(State, Source, Bindings) > limit.max_import_keys or import.keys_over_limits(State, Document, Clip, Source, Bindings)` | `err:key.limit_exceeded` | `REQ-ANI-044` |
| 16 | `import.channel_total(State, Document, Clip, Bindings) > limit.max_channels_per_clip` | `err:clip.limit_exceeded` | `REQ-ANI-044` |
| 17 | `true` | `ok(clip.imported_state(State, Replica, Document, Clip, Source, Bindings), import.key_total(State, Source, Bindings), [])` | `REQ-ANI-044`, `REQ-ANI-042`, `REQ-ANI-043` |

Algorithm: for each binding in list order, one channel is created with `Keys` driver, `enabled = true`, the target validated as in `clip.add_channel`; for each `BakedKey` of the binding's baked channel, in its order, the key time is the key's `time_us` (an integer, so no rounding is applied) and the value is its components as `ChannelValue` (Scalar, Vec3 or Quat; each Quat is checked by the Quat key rule of retarget-onion-playback.md §1.1 and is never divided by its norm, so a failing value is refused with `err:key.value_invalid`), with curve `Linear` (Quat: `Linear` slerp). The command is one undo step. It is synchronous pure work whose bound is the named constant `MAX_IMPORT_KEYS` (65,536 keys in total over the bindings, limits.md), so it may run inside the transition (rulings-r1 R2.8, ADR-0471, ADR-1063). An import above `MAX_IMPORT_KEYS` is refused with `err:key.limit_exceeded` and is not split and not run as a job: no job kind or command takes a baked source (`AnimBake` samples a driver, drivers.md §3), so that refusal is the only behaviour for a larger import.

### cmd:clip.delete — Delete a clip

- **Satisfies:** REQ-ANI-002, REQ-ANI-009
- **Gating:** REQ-ANI-002, REQ-ANI-009
- **Effects:** none
- **Limits:** none
- **Payload:** `ClipCommand::Delete` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.in_use` (details `referrers`: each `{ rule, id }` for layers of any binding in the document (`R-ANI-R1`) and states of any machine (`R-ANI-R2`)); `err:anim.in_use` (a playback of the session has this clip as its `Clip` target; details `document`). Nothing changes when refused.
- **Undo:** One step restores the clip with its channels, keys and events.
- **Surfaces:** MCP `clip_delete`; CLI `eidovra clip delete`; UI `ui:panel.timeline` (delete clip action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-009` |
| 6 | `clip.referrers(State, Document, Clip) \== []` | `err:clip.in_use` | `REQ-ANI-009` |
| 7 | `playback.has_clip_target(State, Document, Clip)` | `err:anim.in_use` | `REQ-ANI-009` |
| 8 | `true` | `ok(clip.removed_state(State, Document, Clip), unit, [])` | `REQ-ANI-002`, `REQ-ANI-009` |

Algorithm: gates; collect referrers; refuse if any; remove clip.

### cmd:clip.rename — Rename a clip

- **Satisfies:** REQ-ANI-002
- **Gating:** REQ-ANI-002, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes
- **Payload:** `ClipCommand::Rename` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ClipName }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.invalid_name`.
- **Undo:** One step restores the old name.
- **Surfaces:** MCP `clip_rename`; CLI `eidovra clip rename`; UI `ui:panel.properties` (clip name field).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-002` |
| 6 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-002` |
| 7 | `true` | `ok(clip.renamed_state(State, Document, Clip, Name), unit, [])` | `REQ-ANI-002` |

### cmd:clip.set_timing — Set duration, loop mode and additive reference

- **Satisfies:** REQ-ANI-002, REQ-ANI-012, REQ-ANI-011
- **Gating:** REQ-ANI-002, REQ-ANI-012, REQ-ANI-011, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_clip_duration_us
- **Payload:** `ClipCommand::SetTiming` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, duration: TimeUs, loop_mode: LoopMode, additive_ref: TimeUs }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.duration_invalid`; `err:clip.duration_below_keys` (a key or event lies beyond the new duration; details: `time`, `limit`); `err:clip.duration_below_reference` (a state of a machine that uses this clip has a `cycle_offset` beyond the new duration, or a transition from such a state has an `AtTime` exit beyond it; details: `state`, `limit`); `err:clip.additive_ref_out_of_range`.
- **Undo:** One step restores the previous three values.
- **Surfaces:** MCP `clip_set_timing`; CLI `eidovra clip timing`; UI `ui:panel.properties` (duration, loop and reference fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-002` |
| 6 | `Duration < 1 or Duration > limit.max_clip_duration_us` | `err:clip.duration_invalid` | `REQ-ANI-002` |
| 7 | `AdditiveRef < 0 or AdditiveRef > Duration` | `err:clip.additive_ref_out_of_range` | `REQ-ANI-011` |
| 8 | `clip.max_key_or_event_time(State, Document, Clip) > Duration` | `err:clip.duration_below_keys` | `REQ-ANI-012` |
| 9 | `clip.reference_beyond(State, Document, Clip, Duration)` | `err:clip.duration_below_reference` | `REQ-ANI-011` |
| 10 | `true` | `ok(clip.timing_state(State, Document, Clip, Duration, LoopMode, AdditiveRef), unit, [])` | `REQ-ANI-002`, `REQ-ANI-012` |

Algorithm: gates; range checks; `max(all key times, all event times) <= duration`; for every state of every machine of the document
that uses this clip, `cycle_offset <= duration` and, for every transition from that state, `AtTime(t)` has `t <= duration`; assign;
the keys and events are not moved.

### cmd:clip.add_channel — Add a channel with an empty key driver

- **Satisfies:** REQ-ANI-001, REQ-ANI-004, REQ-ANI-005, REQ-ANI-007
- **Gating:** REQ-ANI-001, REQ-ANI-004, REQ-ANI-005, REQ-ANI-007, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes, limit.max_channels_per_clip
- **Payload:** `ClipCommand::AddChannel` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ChannelName, target: ChannelTarget }`.
- **Result:** `Id<Channel>` (`chn_`).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.invalid_name`; `err:clip.target_invalid` (unknown object, or parameter the owner does not declare, or kind not allowed); `err:clip.duplicate_target`; `err:clip.limit_exceeded` (channels per clip, `MAX_CHANNELS_PER_CLIP`); `err:anim.binding_asset_mismatch` (a target outside the asset of the binding that uses this clip, when the clip is bound).
- **Undo:** One step removes the channel.
- **Surfaces:** MCP `clip_add_channel`; CLI `eidovra clip channel add`; UI `ui:panel.timeline` (add track action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-001` |
| 6 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-001` |
| 7 | `\+ channel.target_valid(State, Document, Target)` | `err:clip.target_invalid` | `REQ-ANI-004` |
| 8 | `clip.has_enabled_target(State, Document, Clip, Target)` | `err:clip.duplicate_target` | `REQ-ANI-005` |
| 9 | `array.len(channels(clip.get(State, Document, Clip))) >= limit.max_channels_per_clip` | `err:clip.limit_exceeded` | `REQ-ANI-001` |
| 10 | `clip.is_bound(State, Document, Clip) and \+ clip.binding_asset_contains(State, Document, Clip, Target)` | `err:anim.binding_asset_mismatch` | `REQ-ANI-007` |
| 11 | `true` | `ok(clip.channel_added_state(State, Replica, Document, Clip, Name, Target), clip.channel_id(State, Replica), [])` | `REQ-ANI-001`, `REQ-ANI-004`, `REQ-ANI-005`, `REQ-ANI-007` |

Algorithm: gates; `target` validated by its owner (the owner's validator is called through the owner's pure function; `ComponentParameter`, `MaterialParameter` and `GeneratorParameter` use the descriptors, REQ-ANI-004); duplicate check on enabled targets; new channel with `driver = Keys(vec![])`, `enabled = true`.

### cmd:clip.remove_channel — Remove a channel and its keys

- **Satisfies:** REQ-ANI-001
- **Gating:** REQ-ANI-001
- **Effects:** none
- **Limits:** none
- **Payload:** `ClipCommand::RemoveChannel` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, confirm_lose: u32 }`. `confirm_lose` is the number of keys of the channel, the count the dry run reports.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** One undo step restores the channel with its keys.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the channel and its keys; the dry run reports the counts by kind (keys per channel) and the ids in ascending order.
- **Surfaces:** MCP `clip_remove_channel`; CLI `eidovra clip channel remove`; UI `ui:panel.timeline` (delete track action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-001` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-001` |
| 7 | `ConfirmLose \== destructive.dry_run_count(State, Document, Clip, Channel)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 8 | `true` | `ok(clip.channel_removed_state(State, Document, Clip, Channel), unit, [])` | `REQ-ANI-001` |

### cmd:clip.set_channel_enabled — Enable or disable a channel

- **Satisfies:** REQ-ANI-005, REQ-ANI-030
- **Gating:** REQ-ANI-005, REQ-ANI-030
- **Effects:** none
- **Limits:** none
- **Payload:** `ClipCommand::SetChannelEnabled` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, enabled: bool }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found; `err:clip.duplicate_target` (enabling a channel whose target is already enabled elsewhere in the clip).
- **Undo:** One step restores the flag.
- **Surfaces:** MCP `clip_set_channel_enabled`; CLI `eidovra clip channel enable`; UI `ui:panel.timeline` (track visibility toggle).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-005` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-005` |
| 7 | `Enabled == true and clip.target_enabled_elsewhere(State, Document, Clip, Channel)` | `err:clip.duplicate_target` | `REQ-ANI-005`, `REQ-ANI-030` |
| 8 | `true` | `ok(clip.channel_enabled_state(State, Document, Clip, Channel, Enabled), unit, [])` | `REQ-ANI-005`, `REQ-ANI-030` |

### cmd:clip.set_driver — Set the driver of a channel

- **Satisfies:** REQ-ANI-003, REQ-ANI-041, REQ-ANI-042, REQ-ANI-046
- **Gating:** REQ-ANI-003, REQ-ANI-041, REQ-ANI-042, REQ-ANI-046
- **Effects:** none
- **Limits:** none
- **Payload:** `ClipCommand::SetDriver` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, driver: DriverSpec }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found; `err:clip.driver_invalid` (a parameter outside its range, drivers.md §1 and §2); `err:clip.driver_kind_mismatch` (the driver's shape is not allowed for the target's value kind, model.md driver shape table: for example `Components` on a Scalar target, `Euler` on a Color target, a `Procedural` driver on a Bool target); `err:anim.recording_not_pinned` (a Recorded driver whose recording is not in the project store, ADR-0660).
- **Algorithm:** the shape is checked against the table of model.md before the parameters are checked; `Keys` is always allowed (ADR-0667).
- **Undo:** One step restores the previous driver with its keys.
- **Surfaces:** MCP `clip_set_driver`; CLI `eidovra clip channel driver`; UI `ui:panel.properties` (driver selector).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 7 | `\+ driver.shape_allowed(Driver, channel_target(State, Document, Clip, Channel))` | `err:clip.driver_kind_mismatch` | `REQ-ANI-003` |
| 8 | `driver.parameters_invalid(Driver)` | `err:clip.driver_invalid` | `REQ-ANI-041` |
| 9 | `driver.recorded_not_pinned(State, Project, Driver)` | `err:anim.recording_not_pinned` | `REQ-ANI-042` |
| 10 | `true` | `ok(clip.driver_state(State, Document, Clip, Channel, Driver), unit, [])` | `REQ-ANI-003`, `REQ-ANI-041`, `REQ-ANI-042`, `REQ-ANI-046` |

### cmd:clip.add_event — Add an event

- **Satisfies:** REQ-ANI-008
- **Gating:** REQ-ANI-008, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_event_name_bytes, limit.max_events_per_clip, limit.max_text_event_payload_bytes
- **Payload:** `ClipCommand::AddEvent` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, time: TimeUs, name: EventName, payload: EventPayload }`.
- **Result:** `Id<AnimEvent>` (`aev_`).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.event_time_out_of_range`; `err:clip.event_name_invalid`; `err:clip.limit_exceeded` (events per clip, `MAX_EVENTS_PER_CLIP`); `err:clip.event_payload_invalid` (text longer than 256 bytes or control characters).
- **Undo:** One step removes the event.
- **Surfaces:** MCP `clip_add_event`; CLI `eidovra clip event add`; UI `ui:panel.timeline` (event marker action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-008` |
| 6 | `Time < 0 or Time > clip_duration(State, Document, Clip)` | `err:clip.event_time_out_of_range` | `REQ-ANI-008` |
| 7 | `\+ event.name_ok(Name, limit.max_event_name_bytes)` | `err:clip.event_name_invalid` | `REQ-ANI-008` |
| 8 | `array.len(events(clip.get(State, Document, Clip))) >= limit.max_events_per_clip` | `err:clip.limit_exceeded` | `REQ-ANI-008` |
| 9 | `\+ event.payload_ok(Payload, limit.max_text_event_payload_bytes)` | `err:clip.event_payload_invalid` | `REQ-ANI-008` |
| 10 | `true` | `ok(clip.event_added_state(State, Replica, Document, Clip, Time, Name, Payload), clip.event_id(State, Replica), [])` | `REQ-ANI-008` |

### cmd:clip.remove_event — Remove an event

- **Satisfies:** REQ-ANI-008
- **Gating:** REQ-ANI-008
- **Effects:** none
- **Limits:** none
- **Payload:** `ClipCommand::RemoveEvent` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, event: Id<AnimEvent> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.event_not_found`.
- **Undo:** One step restores the event.
- **Surfaces:** MCP `clip_remove_event`; CLI `eidovra clip event remove`; UI `ui:panel.timeline` (delete marker action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-008` |
| 6 | `\+ clip.has_event(State, Document, Clip, Event)` | `err:clip.event_not_found` | `REQ-ANI-008` |
| 7 | `true` | `ok(clip.event_removed_state(State, Document, Clip, Event), unit, [])` | `REQ-ANI-008` |

### cmd:clip.set_event — Replace the fields of an event

- **Satisfies:** REQ-ANI-008
- **Gating:** REQ-ANI-008, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_event_name_bytes, limit.max_text_event_payload_bytes
- **Payload:** `ClipCommand::SetEvent` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, event: Id<AnimEvent>, time: TimeUs, name: EventName, payload: EventPayload }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.event_not_found`; the errors of `cmd:clip.add_event` for the new values: `err:clip.event_time_out_of_range`, `err:clip.event_name_invalid`, `err:clip.event_payload_invalid`.
- **Undo:** One step restores the previous fields.
- **Surfaces:** MCP `clip_set_event`; CLI `eidovra clip event set`; UI `ui:panel.properties` (event fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-008` |
| 6 | `\+ clip.has_event(State, Document, Clip, Event)` | `err:clip.event_not_found` | `REQ-ANI-008` |
| 7 | `Time < 0 or Time > clip_duration(State, Document, Clip)` | `err:clip.event_time_out_of_range` | `REQ-ANI-008` |
| 8 | `\+ event.name_ok(Name, limit.max_event_name_bytes)` | `err:clip.event_name_invalid` | `REQ-ANI-008` |
| 9 | `\+ event.payload_ok(Payload, limit.max_text_event_payload_bytes)` | `err:clip.event_payload_invalid` | `REQ-ANI-008` |
| 10 | `true` | `ok(clip.event_set_state(State, Document, Clip, Event, Time, Name, Payload), unit, [])` | `REQ-ANI-008` |

### cmd:clip.create_from_tag — Create a sprite-frame clip from an PXL tag

- **Satisfies:** REQ-ANI-001, REQ-ANI-006, REQ-ANI-046
- **Gating:** REQ-ANI-001, REQ-ANI-006, REQ-ANI-046, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes, limit.max_keys_per_channel, limit.max_clips_per_document, limit.max_clip_duration_us
- **Payload:** `ClipCommand::CreateFromTag` — `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag>, name: ClipName }`.
- **Result:** `Id<Clip>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found; `err:clip.sprite_tag_invalid` (the sprite is not in the document, or the tag is not a tag of the sprite); `err:clip.invalid_name`; `err:key.limit_exceeded` (expanded sequence longer than 65,536 keys, drivers.md §5.1); `err:clip.limit_exceeded` (clips per document, `MAX_CLIPS_PER_DOCUMENT`, limits.md §1); `err:clip.duration_invalid` (expanded duration above `MAX_CLIP_DURATION_US`, drivers.md §5.2).
- **Undo:** One step removes the clip.
- **Surfaces:** MCP `clip_create_from_tag`; CLI `eidovra clip from-tag`; UI `ui:panel.timeline` (tag context action "Create clip").

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ sprite.has_tag(State, Document, Sprite, Tag)` | `err:clip.sprite_tag_invalid` | `REQ-ANI-046` |
| 5 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-001` |
| 6 | `tag.expanded_key_count(State, Document, Sprite, Tag) > limit.max_keys_per_channel` | `err:key.limit_exceeded` | `REQ-ANI-006` |
| 7 | `array.len(clips(document_of(State, Document))) >= limit.max_clips_per_document` | `err:clip.limit_exceeded` | `REQ-ANI-001` |
| 8 | `tag.expanded_duration(State, Document, Sprite, Tag) > limit.max_clip_duration_us` | `err:clip.duration_invalid` | `REQ-ANI-006` |
| 9 | `true` | `ok(clip.from_tag_state(State, Replica, Document, Sprite, Tag, Name), clip.created_id(State, Replica), [])` | `REQ-ANI-001`, `REQ-ANI-006`, `REQ-ANI-046` |

Algorithm: drivers.md §5.1 to §5.2 (sequence `S`, key times, loop mode, duration); one `SpriteFrame` channel named after the
tag; `additive_ref = 0`.

### cmd:clip.retarget — Create a clip for another asset

- **Satisfies:** REQ-ANI-049, REQ-ANI-050
- **Gating:** REQ-ANI-049, REQ-ANI-050, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes, limit.max_clips_per_document, limit.max_channels_per_clip
- **Payload:** `ClipCommand::Retarget` — `{ project: Id<Project>, document: Id<Document>, source_clip: Id<Clip>, map: RetargetMap, destination: Id<Asset>, unmapped: UnmappedPolicy, name: ClipName }`; `map` is the consumed `RetargetMap` (RIG).
- **Result:** `RetargetResult { clip: Id<Clip>, omitted: u32 }`: the new clip and the number of channels omitted by `Drop` (0 under `Reject`).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:asset.not_found` (destination); `err:clip.retarget_unmapped` (details: `channel`, `reason` one of `unmapped`, `destination_missing`, `driver_not_keys`; under `Reject` the first such channel in id order); `err:clip.duplicate_target` (two mapped channels share a target, under both policies); `err:clip.invalid_name`; `err:clip.limit_exceeded`.
- **Undo:** One step removes the new clip.
- **Surfaces:** MCP `clip_retarget`; CLI `eidovra clip retarget`; UI `ui:panel.properties` (retarget to asset action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, SourceClip)` | `err:clip.not_found` | `REQ-ANI-049` |
| 6 | `\+ asset.exists(State, Document, Destination)` | `err:asset.not_found` | `REQ-ANI-049` |
| 7 | `Unmapped == Reject() and retarget.has_unmapped(State, Document, SourceClip, Map, Destination)` | `err:clip.retarget_unmapped` | `REQ-ANI-050` |
| 8 | `retarget.duplicate_target(State, Document, SourceClip, Map, Destination, Unmapped)` | `err:clip.duplicate_target` | `REQ-ANI-050` |
| 9 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-049` |
| 10 | `array.len(clips(document_of(State, Document))) >= limit.max_clips_per_document or retarget.channel_total(State, Document, SourceClip, Map, Unmapped) > limit.max_channels_per_clip` | `err:clip.limit_exceeded` | `REQ-ANI-049` |
| 11 | `true` | `ok(clip.retargeted_state(State, Replica, Document, SourceClip, Map, Destination, Unmapped, Name), RetargetResult(clip.created_id(State, Replica), retarget.omitted(State, Document, SourceClip, Map, Destination, Unmapped)), [])` | `REQ-ANI-049`, `REQ-ANI-050` |

Algorithm: retarget-onion-playback.md §1.1 and §1.2; the new clip has fresh ids for the clip, channels, keys and events.

### cmd:clip.duplicate — Copy a clip with fresh ids

- **Satisfies:** REQ-ANI-002, REQ-ANI-001
- **Gating:** REQ-ANI-002, REQ-ANI-001, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_name_bytes, limit.max_clips_per_document
- **Payload:** `ClipCommand::Duplicate` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, name: ClipName }`.
- **Result:** `Id<Clip>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:clip.invalid_name`; `err:clip.limit_exceeded`.
- **Undo:** One step removes the copy.
- **Surfaces:** MCP `clip_duplicate`; CLI `eidovra clip duplicate`; UI `ui:panel.timeline` (duplicate action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-002` |
| 6 | `\+ name.ok(Name, limit.max_name_bytes)` | `err:clip.invalid_name` | `REQ-ANI-002` |
| 7 | `array.len(clips(document_of(State, Document))) >= limit.max_clips_per_document` | `err:clip.limit_exceeded` | `REQ-ANI-002` |
| 8 | `true` | `ok(clip.duplicated_state(State, Replica, Document, Clip, Name), clip.created_id(State, Replica), [])` | `REQ-ANI-002`, `REQ-ANI-001` |

Algorithm: deep copy of the clip value; every id (clip, channel, keyframe, event) is allocated afresh, in the iteration order
of the source (`OrdMap` id order), so the copy is deterministic.

## 4. Key commands

### cmd:key.insert — Insert a key

- **Satisfies:** REQ-ANI-003, REQ-ANI-004, REQ-ANI-006, REQ-ANI-018, REQ-ANI-025
- **Gating:** REQ-ANI-003, REQ-ANI-004, REQ-ANI-006, REQ-ANI-018, REQ-ANI-025, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_keys_per_channel, limit.max_keys_per_clip
- **Payload:** `KeyCommand::Insert` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, time: TimeUs, value: ChannelValue, curve: AnimCurve, tangents: TangentMode }`.
- **Result:** `Id<Keyframe>` (`kfr_`).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys; `err:key.time_out_of_range` (time outside `[0, duration]`); `err:key.time_occupied`; `err:key.value_invalid` (non-finite component, quaternion failing the Quat key rule `| |q| − 1 | <= GEO_EPS_UNIT` of retarget-onion-playback.md §1.1, colour outside `0..=255`, text or enum value out of range); `err:clip.value_kind_mismatch`; `err:key.curve_not_allowed` (table of curves.md §1); `err:curve.tangent_mode_invalid` (`Free` on a key whose curve is not Bezier-capable); `err:curve.handle_out_of_range`; `err:key.frame_invalid` (`SpriteFrame` value not a frame of the sprite); `err:key.limit_exceeded` (keys per channel, `MAX_KEYS_PER_CHANNEL`; keys per clip, `MAX_KEYS_PER_CLIP`).
- **Undo:** One step removes the key.
- **Surfaces:** MCP `key_insert`; CLI `eidovra key insert`; UI `ui:panel.timeline` (set key at playhead), `ui:panel.properties` (key value field).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-003` |
| 8 | `Time < 0 or Time > clip_duration(State, Document, Clip)` | `err:key.time_out_of_range` | `REQ-ANI-003` |
| 9 | `channel.has_key_at(State, Document, Clip, Channel, Time)` | `err:key.time_occupied` | `REQ-ANI-003` |
| 10 | `\+ value.finite_in_range(Value)` | `err:key.value_invalid` | `REQ-ANI-004`, `REQ-ANI-025` |
| 11 | `value.kind(Value) \== channel.value_kind(State, Document, Clip, Channel)` | `err:clip.value_kind_mismatch` | `REQ-ANI-004` |
| 12 | `\+ curve.allowed(value.kind(Value), Curve)` | `err:key.curve_not_allowed` | `REQ-ANI-018` |
| 13 | `tangents.free(Tangents) and \+ curve.bezier_capable(Curve)` | `err:curve.tangent_mode_invalid` | `REQ-ANI-018` |
| 14 | `insert.handle_out_of_range(State, Document, Clip, Channel, Time, Curve, Tangents)` | `err:curve.handle_out_of_range` | `REQ-ANI-020`, `REQ-ANI-025` |
| 15 | `channel.is_sprite_frame(State, Document, Clip, Channel) and \+ sprite.has_frame(State, Document, Clip, Channel, Value)` | `err:key.frame_invalid` | `REQ-ANI-006` |
| 16 | `channel.key_count(State, Document, Clip, Channel) >= limit.max_keys_per_channel or clip.key_count(State, Document, Clip) >= limit.max_keys_per_clip` | `err:key.limit_exceeded` | `REQ-ANI-003` |
| 17 | `true` | `ok(key.inserted_state(State, Replica, Document, Clip, Channel, Time, Value, Curve, Tangents), key.created_id(State, Replica), [])` | `REQ-ANI-003`, `REQ-ANI-004`, `REQ-ANI-006`, `REQ-ANI-018`, `REQ-ANI-025` |

Algorithm: gates; value kind check (`ChannelValue::kind()` against the target, model.md §1); curve compatibility; `tangents` bounds; find position by binary search on time; refuse equal time; insert at position. The neighbour rule of curves.md §2.3 applies to the split: the previous key's `Free` outgoing handle, the next key's `Free` incoming handle and the new key's own `Free` handles are re-checked against the two new segments; a violation is `err:curve.handle_out_of_range` with the neighbouring key in its details, and nothing changes. Nothing is clamped.

### cmd:key.delete — Delete a key

- **Satisfies:** REQ-ANI-003
- **Gating:** REQ-ANI-003
- **Effects:** none
- **Limits:** none
- **Payload:** `KeyCommand::Delete` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys, err:key.not_found.
- **Undo:** One step restores the key at its index with its id.
- **Surfaces:** MCP `key_delete`; CLI `eidovra key delete`; UI `ui:panel.timeline` (delete key).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-003` |
| 8 | `\+ channel.has_key(State, Document, Clip, Channel, Key)` | `err:key.not_found` | `REQ-ANI-003` |
| 9 | `true` | `ok(key.deleted_state(State, Document, Clip, Channel, Key), unit, [])` | `REQ-ANI-003` |

Algorithm: the key is removed and its two segments merge into one longer segment. The `Free` handles of the surviving keys are
preserved unchanged, because the merged segment is longer than each segment it replaces (curves.md §2.3 policy table).

### cmd:key.move — Change a key's time

- **Satisfies:** REQ-ANI-003, REQ-ANI-025
- **Gating:** REQ-ANI-003, REQ-ANI-025
- **Effects:** none
- **Limits:** none
- **Payload:** `KeyCommand::Move` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, time: TimeUs }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys, err:key.not_found; `err:key.time_out_of_range`; `err:key.time_occupied` (another key of the channel has that time); `err:curve.handle_out_of_range` (a Free handle would leave its segment after the move).
- **Undo:** One step restores the previous time and position.
- **Surfaces:** MCP `key_move`; CLI `eidovra key move`; UI `ui:panel.timeline` (drag key).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-003` |
| 8 | `\+ channel.has_key(State, Document, Clip, Channel, Key)` | `err:key.not_found` | `REQ-ANI-003` |
| 9 | `Time < 0 or Time > clip_duration(State, Document, Clip)` | `err:key.time_out_of_range` | `REQ-ANI-003` |
| 10 | `channel.other_key_at(State, Document, Clip, Channel, Key, Time)` | `err:key.time_occupied` | `REQ-ANI-003` |
| 11 | `move.handle_out_of_range(State, Document, Clip, Channel, Key, Time)` | `err:curve.handle_out_of_range` | `REQ-ANI-025` |
| 12 | `true` | `ok(key.moved_state(State, Document, Clip, Channel, Key, Time), unit, [])` | `REQ-ANI-003`, `REQ-ANI-025` |

Algorithm: move the key to its new sorted position; time occupancy is checked against the other keys only; the moved key keeps its id.

### cmd:key.set_value — Change a key's value

- **Satisfies:** REQ-ANI-004, REQ-ANI-025
- **Gating:** REQ-ANI-004, REQ-ANI-025
- **Effects:** none
- **Limits:** none
- **Payload:** `KeyCommand::SetValue` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, value: ChannelValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys, err:key.not_found; `err:key.value_invalid`; `err:clip.value_kind_mismatch`; `err:key.frame_invalid`.
- **Undo:** One step restores the value.
- **Surfaces:** MCP `key_set_value`; CLI `eidovra key value`; UI `ui:panel.properties` (value field), `ui:panel.timeline` (edit value).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-004` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-004` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-004` |
| 8 | `\+ channel.has_key(State, Document, Clip, Channel, Key)` | `err:key.not_found` | `REQ-ANI-004` |
| 9 | `\+ value.finite_in_range(Value)` | `err:key.value_invalid` | `REQ-ANI-004`, `REQ-ANI-025` |
| 10 | `value.kind(Value) \== channel.value_kind(State, Document, Clip, Channel)` | `err:clip.value_kind_mismatch` | `REQ-ANI-004` |
| 11 | `channel.is_sprite_frame(State, Document, Clip, Channel) and \+ sprite.has_frame(State, Document, Clip, Channel, Value)` | `err:key.frame_invalid` | `REQ-ANI-006` |
| 12 | `true` | `ok(key.value_state(State, Document, Clip, Channel, Key, Value), unit, [])` | `REQ-ANI-004`, `REQ-ANI-025` |

### cmd:key.set_curve — Set the segment after a key

- **Satisfies:** REQ-ANI-018, REQ-ANI-003
- **Gating:** REQ-ANI-018, REQ-ANI-003
- **Effects:** none
- **Limits:** none
- **Payload:** `KeyCommand::SetCurve` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, curve: AnimCurve }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys, err:key.not_found; `err:key.curve_not_allowed`.
- **Undo:** One step restores the curve. For a key with no following key the curve is stored and ignored.
- **Surfaces:** MCP `key_set_curve`; CLI `eidovra key curve`; UI `ui:panel.timeline` (curve menu of a key).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-018` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-018` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-018` |
| 8 | `\+ channel.has_key(State, Document, Clip, Channel, Key)` | `err:key.not_found` | `REQ-ANI-018` |
| 9 | `\+ curve.allowed(channel.value_kind(State, Document, Clip, Channel), Curve)` | `err:key.curve_not_allowed` | `REQ-ANI-018` |
| 10 | `true` | `ok(key.curve_state(State, Document, Clip, Channel, Key, Curve), unit, [])` | `REQ-ANI-018`, `REQ-ANI-003`, `INV-ANI-006` |

Algorithm: the key's `tangents` are kept unchanged. They are inert when no Bezier segment touches the key (INV-ANI-006), so
switching the curve away from Bezier loses no data and switching back restores the previous handles.

## 5. Curve commands

### cmd:curve.set_tangents — Set a key's tangent mode

- **Satisfies:** REQ-ANI-020, REQ-ANI-025
- **Gating:** REQ-ANI-020, REQ-ANI-025
- **Effects:** none
- **Limits:** none
- **Payload:** `CurveCommand::SetTangents` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, tangents: TangentMode }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys, err:key.not_found; `err:curve.tangent_mode_invalid` (a `Free` handle on a Quat key); `err:key.value_invalid` (non-finite handle component); `err:curve.handle_out_of_range` (a `Free` handle outside the bounds of curves.md §2.3).
- **Undo:** One step restores the previous mode with its handles.
- **Surfaces:** MCP `curve_set_tangents`; CLI `eidovra curve tangents`; UI `ui:panel.timeline` (curve editor handles and tangent menu).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-020` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-020` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-020` |
| 8 | `\+ channel.has_key(State, Document, Clip, Channel, Key)` | `err:key.not_found` | `REQ-ANI-020` |
| 9 | `tangents.free(Tangents) and channel.value_kind(State, Document, Clip, Channel) == quat` | `err:curve.tangent_mode_invalid` | `REQ-ANI-020` |
| 10 | `\+ tangents.finite(Tangents)` | `err:key.value_invalid` | `REQ-ANI-025` |
| 11 | `tangents.out_of_bounds(State, Document, Clip, Channel, Key, Tangents)` | `err:curve.handle_out_of_range` | `REQ-ANI-020`, `REQ-ANI-025` |
| 12 | `true` | `ok(curve.tangents_state(State, Document, Clip, Channel, Key, Tangents), unit, [])` | `REQ-ANI-020`, `REQ-ANI-025` |

A non-finite handle component is refused with `err:key.value_invalid` (row 10) before the bounds of a `Free` handle are tested (row 11): a bound test on a non-finite value has no meaning.

### cmd:curve.simplify — Start key reduction of a channel

- **Satisfies:** REQ-ANI-023, REQ-ANI-025
- **Gating:** REQ-ANI-023, REQ-ANI-025, REQ-ANI-054
- **Effects:** eff:Job
- **Limits:** limit.max_tolerance, limit.max_simplify_points
- **Payload:** `CurveCommand::Simplify` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, tolerance: f64 }`.
- **Result:** `JobId` of the `CurveSimplify` job. No state changes; no revision.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys; `err:curve.tolerance_invalid` (NaN, infinite, negative, or above `1e6`); `err:curve.simplify_requires_linear`; `err:curve.simplify_limit` (more than 8,192 keys).
- **Undo:** None at this command; the commit is the undo step.
- **Surfaces:** MCP `curve_simplify`; CLI `eidovra curve simplify`; UI `ui:panel.timeline` (simplify action, tolerance field).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-023` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-023` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-023`, `REQ-ANI-003` |
| 8 | `(\+ f64.finite(Tolerance)) or Tolerance < 0 or Tolerance > limit.max_tolerance` | `err:curve.tolerance_invalid` | `REQ-ANI-023` |
| 9 | `\+ channel.all_linear(State, Document, Clip, Channel)` | `err:curve.simplify_requires_linear` | `REQ-ANI-023` |
| 10 | `channel.key_count(State, Document, Clip, Channel) > limit.max_simplify_points` | `err:curve.simplify_limit` | `REQ-ANI-023` |
| 11 | `true` | `ok(State, curve.simplify_job_id(State, Document, Clip, Channel, Tolerance), [Job(CurveSimplify(channel.keys_hash(State, Document, Clip, Channel), Tolerance))])` | `REQ-ANI-023`, `REQ-ANI-025`, `ADR-0664` |

A channel whose driver is not `Keys` is refused with `err:key.driver_not_keys` (row 7), so `err:curve.simplify_requires_linear` (row 9, `channel.all_linear`) is returned only for a `Keys` channel that holds a non-`Linear` segment.

Algorithm: the command validates and emits `Effect::Job(CurveSimplify)` with the channel's keys' `ContentHash` (ADR-0664); the job runs curves.md §6.

### cmd:curve.simplify_commit — Apply a reduction

- **Satisfies:** REQ-ANI-023
- **Gating:** REQ-ANI-023
- **Effects:** none
- **Limits:** none
- **Payload:** `CurveCommand::SimplifyCommit` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, job: JobId }`.
- **Result:** `u32`, the number of removed keys.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found, err:key.driver_not_keys; `err:anim.bake_stale` (the channel's keys changed since the job started); `err:anim.job_result_missing`.
- **Undo:** One step restores all removed keys with their ids, values and positions.
- **Surfaces:** MCP `curve_simplify_commit`; CLI `eidovra curve simplify --commit`; UI `ui:panel.timeline` (applies the finished simplify job).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-023` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-023` |
| 7 | `\+ channel.is_keys(State, Document, Clip, Channel)` | `err:key.driver_not_keys` | `REQ-ANI-023` |
| 8 | `channel.keys_hash(State, Document, Clip, Channel) \== job.input_hash(State, Job)` | `err:anim.bake_stale` | `REQ-ANI-023` |
| 9 | `\+ derived.has(State, job.output_hash(State, Job))` | `err:anim.job_result_missing` | `REQ-ANI-023` |
| 10 | `true` | `ok(curve.simplified_state(State, Document, Clip, Channel, Job), curve.removed_count(State, Job), [])` | `REQ-ANI-023` |

Algorithm: removed keys are deleted; kept keys keep ids and become `Linear` on their outgoing segment.

### cmd:curve.scale_time — Retime keys around a pivot

- **Satisfies:** REQ-ANI-003, REQ-ANI-001
- **Gating:** REQ-ANI-003, REQ-ANI-001, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.min_time_scale_permille, limit.max_time_scale_permille
- **Payload:** `CurveCommand::ScaleTime` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, pivot: TimeUs, factor_permille: u32 }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found, err:clip.channel_not_found; `err:key.time_out_of_range` (a new time outside `[0, duration]`, or a factor outside `1..=16000` permille); `err:key.time_occupied` (two keys map to one time, or a key maps onto the time of a key that is not moved); `err:curve.handle_out_of_range` (a Free handle would leave its segment).
- **Undo:** One step restores all key times.
- **Surfaces:** MCP `curve_scale_time`; CLI `eidovra curve retime`; UI `ui:panel.timeline` (scale selection command).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-003` |
| 6 | `\+ clip.has_channel(State, Document, Clip, Channel)` | `err:clip.channel_not_found` | `REQ-ANI-003` |
| 7 | `FactorPermille < limit.min_time_scale_permille or FactorPermille > limit.max_time_scale_permille or scale.any_time_outside(State, Document, Clip, Channel, Pivot, FactorPermille)` | `err:key.time_out_of_range` | `REQ-ANI-003` |
| 8 | `scale.times_collide(State, Document, Clip, Channel, Pivot, FactorPermille)` | `err:key.time_occupied` | `REQ-ANI-003` |
| 9 | `scale.handle_out_of_range(State, Document, Clip, Channel, Pivot, FactorPermille)` | `err:curve.handle_out_of_range` | `REQ-ANI-003` |
| 10 | `true` | `ok(curve.scaled_state(State, Document, Clip, Channel, Pivot, FactorPermille), unit, [])` | `REQ-ANI-003`, `REQ-ANI-001` |

```noema clip.scale_time
def clip.scaled_time :: i128 -> i128 -> i128 -> i128.
clip.scaled_time(Pivot, T, FactorPermille) := Pivot + math.round_half_even_div((T - Pivot) * FactorPermille, 1000).

def math.round_half_even_div :: i128 -> i128 -> i128.
math.round_half_even_div(N, D) :=
    (   N < 0 -> - math.round_half_even_div(- N, D)
    ;   (N rem D) * 2 < D -> N / D
    ;   (N rem D) * 2 > D -> N / D + 1
    ;   (N / D) rem 2 == 0 -> N / D
    ;   N / D + 1
    ).
```

The block restates the algorithm line of `cmd:curve.scale_time`. The arguments are exact `i128` integers (no wrap), and the product `(T - Pivot) * FactorPermille` is exact. `math.round_half_even_div(N, D)` is the integer nearest to the exact quotient `N / D` with a tie going to the even integer, for `D > 0`; the clause for `N < 0` is the mirror image, which is what round-half-even means for a negative value (`t` below `pivot` gives a negative numerator). `/` and `rem` are used on non-negative operands only, as the forms document requires.

Algorithm: `t' = pivot + round_half_even((t − pivot) × factor_permille / 1000)` computed in `i128` for each key (the
rounding is on the exact integer division by 1000 with half-even ties); keys keep order because the map is strictly
increasing when `factor_permille > 0`; then the occupancy and range checks run on the new times.

## 6. Requirement coverage

Each REQ in [model.md](model.md), [curves.md](curves.md), [drivers.md](drivers.md) and [retarget-onion-playback.md](retarget-onion-playback.md)
that names a command is satisfied by the commands above. The coverage table is generated by `tools/specval.py` into
`traceability/commands.md`.

## 7. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. The gates of section 1 are the first rows of every table, in the order of section 1: `err:project.not_found`, `err:validate.project_not_open` (the order of AC-ARCH-160.1), `err:document.not_found`, `err:clip.not_found`, then `err:clip.channel_not_found` and, for a key command, `err:key.driver_not_keys` and `err:key.not_found`. The `gates` word of an `Errors` field is written out as those codes.

The decisions the tables state, by the owner rules of ADR-1160 and the chosen options of WG-6704:

- **History.** Every document command of this file changes one document, and the transition appends its history entry after success (ADR-1171, decision D1); no row lists a history effect. The key and curve commands that start a job (`curve.simplify`) emit `Job` alone.
- **Key commands.** A key command tests `channel.is_keys` (`err:key.driver_not_keys`) after `err:clip.channel_not_found` and before the key lookup (`err:key.not_found`), because a key cannot be looked up in a channel that holds none. `cmd:curve.simplify` and `cmd:curve.simplify_commit` test it in the same place and report a channel whose driver is not `Keys` as `err:key.driver_not_keys`.
- **Order of failing checks.** The rows follow the gates of section 1, then the order of the `Errors` field (the order decided for `cmd:sprite.create`), except where the text of the section states another order.
- **Non-finite handles.** `cmd:curve.set_tangents` tests a non-finite handle (`err:key.value_invalid`) before the bounds of a `Free` handle (`err:curve.handle_out_of_range`).