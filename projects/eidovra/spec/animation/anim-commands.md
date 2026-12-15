# Commands: anim (bindings, layers, keying, baking, playback) and animstate (state machines)

Owner: ANI. Subsystem index: [index.md](index.md). The clip, key and curve commands are in [clip-commands.md](clip-commands.md).
The payload enums `AnimCommand` and `AnimstateCommand` are owned by ANI and joined into `Command` by variant
(`architecture/commands.md` §1). Queries are in [queries.md](queries.md); errors in [errors.md](errors.md).

## 1. Shared rules

Document commands (`anim.bind`, `anim.unbind`, `anim.layer_*`, `anim.key_pose`, `anim.bake`, every `animstate.*` command
except `animstate.set_param`) follow the gates of [clip-commands.md](clip-commands.md) §1 with two additions:

- **Asset gate.** `asset` is in `document.assets` (`err:asset.not_found`, DATA). An asset without a binding is `err:anim.not_found`
  for every command that needs one.
- **Binding gate.** The binding is the `Component::AnimationBinding` of the asset's root node (DATA `component.*` rules).

Every document command that succeeds appends one history entry: the transition appends one history entry for each document in the revision's `changes` after the command succeeds (ADR-1171, decision D1); no row lists a history effect. `anim.bake` only starts a job and changes no document, so it emits `Job` alone.

Playback and runtime commands (`anim.play`, `anim.pause`, `anim.stop`, `anim.seek`, `anim.step`, `anim.set_speed`,
`animstate.set_param`) change session state only. Their gate is that `document` is open in the session
(`err:anim.document_not_open`). They produce no revision, are not undoable, and are not persisted.

Each stored value that a command creates takes an authored id allocated from the command's replica (contracts §6.2).

## 2. Payload enums

### type:AnimCommand — Payload enum of the `anim` namespace

- **Owner:** ANI

```rust
pub enum AnimCommand {
    Bind        { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
    Unbind      { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
    LayerAdd    { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, spec: AnimLayerSpec },
    LayerRemove { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer> },
    LayerSet    { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer>, spec: AnimLayerSpec },
    LayerReorder{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer>, index: u32 },
    KeyPose     { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, time: TimeUs, entries: Vector<PoseEntry> },
    Bake        { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, spec: BakeSpec },
    BakeCommit  { project: Id<Project>, document: Id<Document>, clip: Id<Clip>, job: JobId },
    Play        { document: Id<Document>, target: PlaybackTarget, now: Timestamp },
    Pause       { document: Id<Document> },
    Stop        { document: Id<Document> },
    Seek        { document: Id<Document>, time: TimeUs },
    Step        { document: Id<Document>, direction: StepDirection, unit: StepUnit },
    SetSpeed    { document: Id<Document>, speed_permille: u32 },
}

pub struct PoseEntry { pub channel: Id<Channel>, pub value: ChannelValue }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StepDirection { Next, Previous }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StepUnit { Key, Marker, Event }      // Key: key times of the target (time.md §6); Marker and Event added by WG-6849 (markers-audio.md §3): the timeline markers and the timeline events of the clip
```

### type:AnimstateCommand — Payload enum of the `animstate` namespace

- **Owner:** ANI

```rust
pub enum AnimstateCommand {
    Create          { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: MachineName, state: StateName, clip: Id<Clip>, speed_permille: u32 },
    Delete          { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> },
    SetBase         { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> },
    ClearBase       { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
    AddState        { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName, clip: Id<Clip>, speed_permille: u32, cycle_offset: TimeUs },
    RemoveState     { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName },
    SetState        { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName, clip: Id<Clip>, speed_permille: u32, cycle_offset: TimeUs },
    AddParam        { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName, kind: StateParamKind, default: StateParamValue },
    RemoveParam     { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName },
    SetTransition   { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, from: StateName, to: StateName, duration: TimeUs, exit: ExitRule, conditions: Vector<Condition>, priority: u16 },
    RemoveTransition{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, from: StateName, to: StateName },
    SetParam        { document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName, value: StateParamValue },
}
```

### type:AnimLayerSpec — Layer value supplied by a command

- **Owner:** ANI

```rust
pub struct AnimLayerSpec {
    pub name: LayerName,                     // 1..=64 bytes, unique within the binding
    pub source: LayerSourceSpec,
    pub blend: LayerBlend,
    pub weight: f64,                         // finite, 0 ..= 1
    pub mask: LayerMask,                     // blending.md §4
    pub enabled: bool,
    pub speed_permille: u32,                 // 1 ..= 8000; Clip sources only (others must be 1000)
    pub offset: TimeUs,                      // Clip sources only (others must be 0)
}

pub enum LayerSourceSpec {
    Clip { clip: Id<Clip> },                          // class 1
    Procedural { channels: Vector<ChannelSpec> },     // class 2; every driver is Procedural
    Physics { channels: Vector<ChannelSpec> },        // class 3; every driver is Recorded
}

pub struct ChannelSpec { pub name: ChannelName, pub target: ChannelTarget, pub driver: DriverSpec }
```

`DriverSpec` is the enum of clip-commands.md §2. Ids of the layer's channels are allocated by the command.

### type:LayerBlend

- **Owner:** ANI

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LayerBlend { Override, Additive }     // blending.md §2 and §3
```

## 3. Binding and layer commands

### cmd:anim.bind — Create the animation binding of an asset

- **Satisfies:** REQ-ANI-007, REQ-ANI-026
- **Gating:** REQ-ANI-007, REQ-ANI-026
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Bind` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `()`. The binding has no base machine, no machines and no layers.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found; `err:anim.binding_exists`; `err:node.not_found` (the asset has no root node, DATA).
- **Undo:** One step removes the binding.
- **Surfaces:** MCP `anim_bind`; CLI `eidovra anim bind`; UI `ui:panel.properties` (Animation section, Add binding).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `binding.exists(State, Document, Asset)` | `err:anim.binding_exists` | `REQ-ANI-007` |
| 7 | `\+ asset.has_root_node(State, Document, Asset)` | `err:node.not_found` | `REQ-ANI-007` |
| 8 | `true` | `ok(anim.bound_state(State, Document, Asset), unit, [])` | `REQ-ANI-007`, `REQ-ANI-026` |

### cmd:anim.unbind — Remove the animation binding

- **Satisfies:** REQ-ANI-007
- **Gating:** REQ-ANI-007
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Unbind` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:anim.in_use` (the binding is the target of a playback in the session).
- **Undo:** One step restores the binding with its machines and layers.
- **Surfaces:** MCP `anim_unbind`; CLI `eidovra anim unbind`; UI `ui:panel.properties` (Remove binding).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `playback.targets_binding(State, Document, Asset)` | `err:anim.in_use` | `REQ-ANI-007` |
| 8 | `true` | `ok(anim.unbound_state(State, Document, Asset), unit, [])` | `REQ-ANI-007` |

### cmd:anim.layer_add — Add a layer

- **Satisfies:** REQ-ANI-026, REQ-ANI-027, REQ-ANI-028, REQ-ANI-029, REQ-ANI-030, REQ-ANI-007
- **Gating:** REQ-ANI-026, REQ-ANI-027, REQ-ANI-028, REQ-ANI-029, REQ-ANI-030, REQ-ANI-007, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_layers_per_binding, limit.min_speed_permille, limit.max_speed_permille, limit.max_clip_duration_us, limit.max_channels_per_layer, limit.max_mask_entries, limit.max_layer_name_bytes
- **Payload:** `AnimCommand::LayerAdd` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, spec: AnimLayerSpec }`.
- **Result:** `Id<AnimLayer>` (`anl_`), appended at the end of the layer list.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:anim.layer_limit_exceeded` (`MAX_LAYERS_PER_BINDING` = 32); `err:anim.layer_source_invalid` (a clip not in the document, a `speed_permille` other than `1000` or an `offset` other than `0` on a source that is not a clip, `offset` outside `0..=MAX_CLIP_DURATION_US`, or a source kind that does not match its channels); `err:anim.speed_invalid` (`speed_permille` outside `1..=8000`); `err:anim.binding_asset_mismatch` (a channel target outside the asset); `err:clip.driver_kind_mismatch` (a driver whose shape is not allowed for its target, model.md); `err:anim.recording_not_pinned` (ADR-0660); `err:anim.layer_channel_limit_exceeded` (more than `MAX_CHANNELS_PER_LAYER` channels); `err:anim.invalid_weight`; `err:anim.invalid_mask` (more than `MAX_MASK_ENTRIES` entries, a weight outside `[0, 1]`, or a `Node`/`Bone` root outside the asset); `err:anim.invalid_name` for the layer name (grammar or length); `err:clip.duplicate_target` (two channels of one procedural or physics source with one target); `err:clip.target_invalid`; `err:clip.driver_invalid`.
- **Undo:** One step removes the layer.
- **Surfaces:** MCP `anim_layer_add`; CLI `eidovra anim layer add`; UI `ui:panel.properties` (Layers list, Add layer).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `array.len(layers(binding_of(State, Document, Asset))) >= limit.max_layers_per_binding` | `err:anim.layer_limit_exceeded` | `REQ-ANI-026`, `REQ-ANI-054` |
| 8 | `layer.source_invalid(State, Document, Spec, limit.max_clip_duration_us)` | `err:anim.layer_source_invalid` | `REQ-ANI-026` |
| 9 | `layer.speed_invalid(Spec, limit.min_speed_permille, limit.max_speed_permille)` | `err:anim.speed_invalid` | `REQ-ANI-026`, `REQ-ANI-054` |
| 10 | `layer.channel_outside_asset(State, Document, Asset, Spec)` | `err:anim.binding_asset_mismatch` | `REQ-ANI-027` |
| 11 | `layer.driver_shape_mismatch(Spec)` | `err:clip.driver_kind_mismatch` | `REQ-ANI-028` |
| 12 | `layer.recording_not_pinned(State, Project, Spec)` | `err:anim.recording_not_pinned` | `REQ-ANI-029` |
| 13 | `layer.channel_count(Spec) > limit.max_channels_per_layer` | `err:anim.layer_channel_limit_exceeded` | `REQ-ANI-027`, `REQ-ANI-054` |
| 14 | `\+ f64.in_unit_interval(layer.weight(Spec))` | `err:anim.invalid_weight` | `REQ-ANI-030` |
| 15 | `layer.mask_invalid(State, Document, Asset, Spec, limit.max_mask_entries)` | `err:anim.invalid_mask` | `REQ-ANI-030`, `REQ-ANI-054` |
| 16 | `\+ name.ok(layer.name(Spec), limit.max_layer_name_bytes)` | `err:anim.invalid_name` | `REQ-ANI-026` |
| 17 | `layer.duplicate_target(Spec)` | `err:clip.duplicate_target` | `REQ-ANI-029` |
| 18 | `layer.target_invalid(State, Document, Spec)` | `err:clip.target_invalid` | `REQ-ANI-027` |
| 19 | `layer.driver_invalid(Spec)` | `err:clip.driver_invalid` | `REQ-ANI-028` |
| 20 | `true` | `ok(anim.layer_added_state(State, Replica, Document, Asset, Spec), anim.layer_id(State, Replica), [])` | `REQ-ANI-026`, `REQ-ANI-027`, `REQ-ANI-028`, `REQ-ANI-029`, `REQ-ANI-030`, `REQ-ANI-007` |

### cmd:anim.layer_remove — Remove a layer

- **Satisfies:** REQ-ANI-026
- **Gating:** REQ-ANI-026
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::LayerRemove` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:anim.layer_not_found`.
- **Undo:** One step restores the layer at its index with its id.
- **Surfaces:** MCP `anim_layer_remove`; CLI `eidovra anim layer remove`; UI `ui:panel.properties` (Layers list, Remove).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ binding.has_layer(State, Document, Asset, Layer)` | `err:anim.layer_not_found` | `REQ-ANI-026` |
| 8 | `true` | `ok(anim.layer_removed_state(State, Document, Asset, Layer), unit, [])` | `REQ-ANI-026` |

### cmd:anim.layer_set — Replace a layer's value

- **Satisfies:** REQ-ANI-027, REQ-ANI-028, REQ-ANI-029, REQ-ANI-030
- **Gating:** REQ-ANI-027, REQ-ANI-028, REQ-ANI-029, REQ-ANI-030, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.min_speed_permille, limit.max_speed_permille, limit.max_clip_duration_us, limit.max_channels_per_layer, limit.max_mask_entries, limit.max_layer_name_bytes
- **Payload:** `AnimCommand::LayerSet` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer>, spec: AnimLayerSpec }`. Channel ids of procedural and physics sources are allocated afresh; the previous channels are removed.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:anim.layer_not_found`; `err:anim.layer_source_invalid` (a clip not in the document, a `speed_permille` other than `1000` or an `offset` other than `0` on a source that is not a clip, `offset` outside `0..=MAX_CLIP_DURATION_US`, or a source kind that does not match its channels); `err:anim.speed_invalid` (`speed_permille` outside `1..=8000`); `err:anim.binding_asset_mismatch` (a channel target outside the asset); `err:clip.driver_kind_mismatch` (a driver whose shape is not allowed for its target, model.md); `err:anim.recording_not_pinned` (ADR-0660); `err:anim.layer_channel_limit_exceeded` (more than `MAX_CHANNELS_PER_LAYER` channels); `err:anim.invalid_weight`; `err:anim.invalid_mask` (more than `MAX_MASK_ENTRIES` entries, a weight outside `[0, 1]`, or a `Node`/`Bone` root outside the asset); `err:anim.invalid_name` for the layer name (grammar or length); `err:clip.duplicate_target` (two channels of one procedural or physics source with one target); `err:clip.target_invalid`; `err:clip.driver_invalid`.
- **Undo:** One step restores the previous layer value.
- **Surfaces:** MCP `anim_layer_set`; CLI `eidovra anim layer set`; UI `ui:panel.properties` (layer fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ binding.has_layer(State, Document, Asset, Layer)` | `err:anim.layer_not_found` | `REQ-ANI-027` |
| 8 | `layer.source_invalid(State, Document, Spec, limit.max_clip_duration_us)` | `err:anim.layer_source_invalid` | `REQ-ANI-026` |
| 9 | `layer.speed_invalid(Spec, limit.min_speed_permille, limit.max_speed_permille)` | `err:anim.speed_invalid` | `REQ-ANI-026`, `REQ-ANI-054` |
| 10 | `layer.channel_outside_asset(State, Document, Asset, Spec)` | `err:anim.binding_asset_mismatch` | `REQ-ANI-027` |
| 11 | `layer.driver_shape_mismatch(Spec)` | `err:clip.driver_kind_mismatch` | `REQ-ANI-028` |
| 12 | `layer.recording_not_pinned(State, Project, Spec)` | `err:anim.recording_not_pinned` | `REQ-ANI-029` |
| 13 | `layer.channel_count(Spec) > limit.max_channels_per_layer` | `err:anim.layer_channel_limit_exceeded` | `REQ-ANI-027`, `REQ-ANI-054` |
| 14 | `\+ f64.in_unit_interval(layer.weight(Spec))` | `err:anim.invalid_weight` | `REQ-ANI-030` |
| 15 | `layer.mask_invalid(State, Document, Asset, Spec, limit.max_mask_entries)` | `err:anim.invalid_mask` | `REQ-ANI-030`, `REQ-ANI-054` |
| 16 | `\+ name.ok(layer.name(Spec), limit.max_layer_name_bytes)` | `err:anim.invalid_name` | `REQ-ANI-026` |
| 17 | `layer.duplicate_target(Spec)` | `err:clip.duplicate_target` | `REQ-ANI-029` |
| 18 | `layer.target_invalid(State, Document, Spec)` | `err:clip.target_invalid` | `REQ-ANI-027` |
| 19 | `layer.driver_invalid(Spec)` | `err:clip.driver_invalid` | `REQ-ANI-028` |
| 20 | `true` | `ok(anim.layer_replaced_state(State, Replica, Document, Asset, Layer, Spec), unit, [])` | `REQ-ANI-027`, `REQ-ANI-028`, `REQ-ANI-029`, `REQ-ANI-030` |

### cmd:anim.layer_reorder — Move a layer in the index order

- **Satisfies:** REQ-ANI-031
- **Gating:** REQ-ANI-031
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::LayerReorder` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, layer: Id<AnimLayer>, index: u32 }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:anim.layer_not_found`; `err:anim.layer_index_out_of_range` (`index >= len`).
- **Undo:** One step restores the previous index.
- **Surfaces:** MCP `anim_layer_reorder`; CLI `eidovra anim layer move`; UI `ui:panel.properties` (Layers list, drag).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ binding.has_layer(State, Document, Asset, Layer)` | `err:anim.layer_not_found` | `REQ-ANI-031` |
| 8 | `Index >= array.len(layers(binding_of(State, Document, Asset)))` | `err:anim.layer_index_out_of_range` | `REQ-ANI-031` |
| 9 | `true` | `ok(anim.layer_moved_state(State, Document, Asset, Layer, Index), unit, [])` | `REQ-ANI-031` |

Algorithm: remove the layer and insert it at `index`; the relative order of the other layers is kept.

## 4. Keying and baking commands

### cmd:anim.key_pose — Key a pose at one time

- **Satisfies:** REQ-ANI-045, REQ-ANI-004, REQ-ANI-006
- **Gating:** REQ-ANI-045, REQ-ANI-004, REQ-ANI-006, REQ-ANI-054
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::KeyPose` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, time: TimeUs, entries: Vector<PoseEntry> }`.
- **Result:** `u32`, the number of entries written (inserted or replaced).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:key.time_out_of_range`; `err:key.driver_not_keys` (an entry names a channel that is not `Keys`); `err:clip.value_kind_mismatch`; `err:key.value_invalid`; `err:key.frame_invalid`; `err:clip.channel_not_found`; `err:key.limit_exceeded` (keys per channel or per clip); `err:curve.handle_out_of_range` (an inserted key's split would leave a `Free` neighbour handle outside its bound, curves.md §2.3). The whole command is refused on the first failing entry; nothing changes.
- **Undo:** One step restores every written channel.
- **Surfaces:** MCP `anim_key_pose`; CLI `eidovra anim key-pose`; UI `ui:panel.viewport` (key pose action), `ui:panel.timeline` (key selected tracks).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-045` |
| 6 | `Time < 0 or Time > clip_duration(State, Document, Clip)` | `err:key.time_out_of_range` | `REQ-ANI-045` |
| 7 | `pose.first_failure(State, Document, Clip, Time, Entries) == driver_not_keys` | `err:key.driver_not_keys` | `REQ-ANI-004` |
| 8 | `pose.first_failure(State, Document, Clip, Time, Entries) == value_kind_mismatch` | `err:clip.value_kind_mismatch` | `REQ-ANI-004` |
| 9 | `pose.first_failure(State, Document, Clip, Time, Entries) == value_invalid` | `err:key.value_invalid` | `REQ-ANI-004` |
| 10 | `pose.first_failure(State, Document, Clip, Time, Entries) == frame_invalid` | `err:key.frame_invalid` | `REQ-ANI-006` |
| 11 | `pose.first_failure(State, Document, Clip, Time, Entries) == channel_not_found` | `err:clip.channel_not_found` | `REQ-ANI-045` |
| 12 | `pose.first_failure(State, Document, Clip, Time, Entries) == key_limit` | `err:key.limit_exceeded` | `REQ-ANI-054` |
| 13 | `pose.first_failure(State, Document, Clip, Time, Entries) == handle_out_of_range` | `err:curve.handle_out_of_range` | `REQ-ANI-045` |
| 14 | `true` | `ok(anim.pose_keyed_state(State, Replica, Document, Clip, Time, Entries), array.len(Entries), [])` | `REQ-ANI-045`, `REQ-ANI-004`, `REQ-ANI-006` |

`pose.first_failure(State, Document, Clip, Time, Entries)` is the failure of the first failing entry, in the order of `Entries`, and `none` when no entry fails ("the whole command is refused on the first failing entry"); when one entry fails several ways, the failure reported is the first of them in the order of the Errors field. The result is the number of entries written (inserted or replaced), which is `array.len(Entries)` because the command is refused unless every entry is written.

Algorithm: drivers.md §4.

### cmd:anim.bake — Start baking procedural or recorded channels to keys

- **Satisfies:** REQ-ANI-043, REQ-ANI-044, REQ-ANI-041, REQ-ANI-042
- **Gating:** REQ-ANI-043, REQ-ANI-044, REQ-ANI-041, REQ-ANI-042, REQ-ANI-054
- **Effects:** eff:Job
- **Limits:** limit.max_rate_hz, limit.max_tolerance, limit.max_bake_samples, limit.max_reduce_samples, limit.max_bake_work
- **Payload:** `AnimCommand::Bake` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, spec: BakeSpec }` (drivers.md §3.1). For `BakeStage::AfterIk` the spec names the asset.
- **Result:** `JobId` of the `AnimBake` job (ADR-0664). No state changes; no revision.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:anim.bake_invalid` (rate, tolerance, duplicate channel, `AfterIk` target absent with reason `ik_target_absent`); `err:anim.already_keyed` (a channel that already holds keys, details `channel`); `err:anim.bake_limit_exceeded` (`MAX_BAKE_SAMPLES`, `MAX_REDUCE_SAMPLES` with reduction, `MAX_BAKE_WORK`); `err:anim.not_found` (`AfterIk` asset without binding).
- **Undo:** None at this command; `cmd:anim.bake_commit` is the undo step.
- **Surfaces:** MCP `anim_bake`; CLI `eidovra anim bake`; UI `ui:panel.properties` (Bake action with rate and tolerance fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-043` |
| 6 | `bake.invalid(State, Document, Clip, Spec, limit.max_rate_hz, limit.max_tolerance)` | `err:anim.bake_invalid` | `REQ-ANI-043`, `REQ-ANI-054` |
| 7 | `bake.channel_already_keyed(State, Document, Clip, Spec)` | `err:anim.already_keyed` | `REQ-ANI-044` |
| 8 | `bake.samples(Spec, Clip) > limit.max_bake_samples or (bake.reduce(Spec) and bake.samples(Spec, Clip) > limit.max_reduce_samples) or bake.work(State, Document, Clip, Spec) > limit.max_bake_work` | `err:anim.bake_limit_exceeded` | `REQ-ANI-043`, `REQ-ANI-054` |
| 9 | `bake.after_ik(Spec) and \+ binding.exists(State, Document, bake.asset(Spec))` | `err:anim.not_found` | `REQ-ANI-041` |
| 10 | `true` | `ok(State, anim.bake_job_id(State, Document, Clip, Spec), [Job(AnimBake(Spec, clip.content_hash(State, Document, Clip)))])` | `REQ-ANI-043`, `REQ-ANI-044`, `REQ-ANI-041`, `REQ-ANI-042`, `ADR-0664` |

### cmd:anim.bake_commit — Apply a finished bake

- **Satisfies:** REQ-ANI-043, REQ-ANI-044
- **Gating:** REQ-ANI-043, REQ-ANI-044, REQ-ANI-054
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::BakeCommit` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, job: JobId }`.
- **Result:** `u32`, the number of keys written across the channels.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:clip.not_found; `err:anim.bake_stale` (the clip changed since the job started); `err:anim.job_result_missing` (the output is not in the derived store); `err:anim.rest_missing` (`AfterIk` stage without a value, reported by the job); `err:key.limit_exceeded` (keys per channel or per clip).
- **Undo:** One step restores every baked channel's driver and keys.
- **Surfaces:** MCP `anim_bake_commit`; CLI `eidovra anim bake --commit`; UI `ui:panel.properties` (Apply finished bake action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ clip.exists(State, Document, Clip)` | `err:clip.not_found` | `REQ-ANI-043` |
| 6 | `clip.content_hash(State, Document, Clip) \== job.input_hash(State, Job)` | `err:anim.bake_stale` | `REQ-ANI-043` |
| 7 | `\+ derived.has(State, job.output_hash(State, Job))` | `err:anim.job_result_missing` | `REQ-ANI-043` |
| 8 | `job.reports_rest_missing(State, Job)` | `err:anim.rest_missing` | `REQ-ANI-044` |
| 9 | `bake.commit_keys_over_limits(State, Document, Clip, Job)` | `err:key.limit_exceeded` | `REQ-ANI-044`, `REQ-ANI-054` |
| 10 | `true` | `ok(anim.bake_committed_state(State, Document, Clip, Job), bake.written_keys(State, Job), [])` | `REQ-ANI-043`, `REQ-ANI-044` |

## 5. Playback commands

Playback is session state (time.md §4). Each command sets the playback of one document. A playback starts with
`PlaybackTarget::Binding` or `PlaybackTarget::Clip`; a second `anim.play` for the same document replaces the target and
keeps the playhead.

### cmd:anim.play — Start playback

- **Satisfies:** REQ-ANI-013, REQ-ANI-014, REQ-ANI-015
- **Gating:** REQ-ANI-013, REQ-ANI-014, REQ-ANI-015
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Play` — `{ document: Id<Document>, target: PlaybackTarget, now: Timestamp }`. `now` is the host clock reading in milliseconds.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`; `err:anim.target_not_found` (asset without binding, or clip not in the document); `err:anim.playback_busy` (a target different from the playback's target while `Playing` or `Paused`; time.md §5.3, AC-ANI-013.3).
- **Undo:** None (session state).
- **Surfaces:** MCP `anim_play`; CLI `eidovra anim play`; UI `ui:panel.timeline` (play button, space bar).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ playback.target_exists(State, Document, Target)` | `err:anim.target_not_found` | `REQ-ANI-013` |
| 3 | `(playback.state_is(State, Document, playing) or playback.state_is(State, Document, paused)) and Target \== playback.target(State, Document)` | `err:anim.playback_busy` | `REQ-ANI-014`, `AC-ANI-013.3` |
| 4 | `true` | `ok(anim.played_state(State, Document, Target, Now), unit, [])` | `REQ-ANI-013`, `REQ-ANI-014`, `REQ-ANI-015` |

The command has no effects of its own: `finalise` emits the `Effect::Timer` from the `anim` wake contribution (ADR-0149), so the outcome lists none. `anim.played_state` sets `last_tick = Some(Now)` and `state = Playing`, restarts the playhead at `0` and replaces the base runtime by `MachineRuntime::initial` when the playhead is at `MAX_PLAYHEAD_US` or a Once clip is `finished` (the restart rule of time.md §8), and otherwise keeps the playhead.

Effects: none of its own. The command sets `last_tick = Some(now)` and `state = Playing`; the playback's wake contribution
`anim` (time.md §8, `anim_next_wake`) then makes `finalise` emit `Effect::Timer(TimerRequest::WakeAt(..))` when the armed wake
changes (ADR-0149 §2). ANI emits no timer effect itself. When the playhead is at `MAX_PLAYHEAD_US`, or a Once clip is `finished`, the playhead restarts
at `0` first and the base runtime is replaced by `MachineRuntime::initial` (time.md §8, restart rule).

### cmd:anim.pause — Hold the playhead

- **Satisfies:** REQ-ANI-013
- **Gating:** REQ-ANI-013
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Pause` — `{ document: Id<Document> }`.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`; `err:anim.no_playback`.
- **Undo:** None (session state).
- **Surfaces:** MCP `anim_pause`; CLI `eidovra anim pause`; UI `ui:panel.timeline` (pause button, space bar).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ playback.exists(State, Document)` | `err:anim.no_playback` | `REQ-ANI-013` |
| 3 | `true` | `ok(anim.paused_state(State, Document), unit, [])` | `REQ-ANI-013` |

Effects: none. The state becomes `Paused`; the `anim` wake contribution (time.md §8) changes with that state, and no `Effect::Timer` is emitted by this command or by ANI (ADR-0149 §3).

### cmd:anim.stop — Stop and return to zero

- **Satisfies:** REQ-ANI-013
- **Gating:** REQ-ANI-013
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Stop` — `{ document: Id<Document> }`.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`.
- **Undo:** None (session state). With a playback, the state becomes `Stopped`, the playhead `0`, `finished` `false`, and the base runtime is replaced by `MachineRuntime::initial` (state-machine.md §1), so its state time is the entry state's `cycle_offset` and its parameters are the declared defaults. With no playback for the document, `anim.stop` is a no-op and creates no record (time.md §4, AC-ANI-013.5).
- **Surfaces:** MCP `anim_stop`; CLI `eidovra anim stop`; UI `ui:panel.timeline` (stop button).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `true` | `ok(anim.stopped_state(State, Document), unit, [])` | `REQ-ANI-013`, `AC-ANI-013.5` |

Effects: none. The state becomes `Stopped`, so the `anim` wake contribution (time.md §8) no longer includes this playback; no `Effect::Timer` is emitted by this command or by ANI (ADR-0149 §3). `anim.stopped_state` is `State` itself when the document has no playback (a no-op that creates no record, AC-ANI-013.5), and otherwise the playback with state `Stopped`, playhead `0`, `finished` false and the base runtime `MachineRuntime::initial`.

### cmd:anim.seek — Move the playhead (scrubbing)

- **Satisfies:** REQ-ANI-013, REQ-ANI-017
- **Gating:** REQ-ANI-013, REQ-ANI-017, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_playhead_us
- **Payload:** `AnimCommand::Seek` — `{ document: Id<Document>, time: TimeUs }`.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`; `err:anim.no_playback`; `err:anim.playback_time_invalid` (`time` outside `0..=MAX_PLAYHEAD_US`).
- **Undo:** None (session state). Does not fire events and does not reset machine runtimes (time.md §7).
- **Surfaces:** MCP `anim_seek`; CLI `eidovra anim seek`; UI `ui:panel.timeline` (scrub bar, playhead drag).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ playback.exists(State, Document)` | `err:anim.no_playback` | `REQ-ANI-013` |
| 3 | `Time < 0 or Time > limit.max_playhead_us` | `err:anim.playback_time_invalid` | `REQ-ANI-013`, `REQ-ANI-054` |
| 4 | `true` | `ok(anim.sought_state(State, Document, Time), unit, [])` | `REQ-ANI-013`, `REQ-ANI-017` |

### cmd:anim.step — Step to the next or previous key time

- **Satisfies:** REQ-ANI-016
- **Gating:** REQ-ANI-016
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimCommand::Step` — `{ document: Id<Document>, direction: StepDirection, unit: StepUnit }`.
- **Result:** `TimeUs`, the new playhead.
- **Errors:** `err:anim.document_not_open`; `err:anim.no_playback`; `err:anim.no_step_target`.
- **Undo:** None (session state).
- **Surfaces:** MCP `anim_step`; CLI `eidovra anim step`; UI `ui:panel.timeline` (previous and next key buttons).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ playback.exists(State, Document)` | `err:anim.no_playback` | `REQ-ANI-013` |
| 3 | `\+ step.target_exists(State, Document, Direction, Unit)` | `err:anim.no_step_target` | `REQ-ANI-016` |
| 4 | `true` | `ok(anim.stepped_state(State, Document, Direction, Unit), step.target_time(State, Document, Direction, Unit), [])` | `REQ-ANI-016` |

### cmd:anim.set_speed — Set playback speed

- **Satisfies:** REQ-ANI-014
- **Gating:** REQ-ANI-014, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.min_speed_permille, limit.max_speed_permille
- **Payload:** `AnimCommand::SetSpeed` — `{ document: Id<Document>, speed_permille: u32 }`.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`; `err:anim.no_playback` (no `AnimPlayback` for the document); `err:anim.speed_invalid` (outside `1..=8000`).
- **Undo:** None (session state).
- **Surfaces:** MCP `anim_set_speed`; CLI `eidovra anim speed`; UI `ui:panel.timeline` (speed field).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ playback.exists(State, Document)` | `err:anim.no_playback` | `REQ-ANI-013` |
| 3 | `SpeedPermille < limit.min_speed_permille or SpeedPermille > limit.max_speed_permille` | `err:anim.speed_invalid` | `REQ-ANI-014`, `REQ-ANI-054` |
| 4 | `true` | `ok(anim.speed_state(State, Document, SpeedPermille), unit, [])` | `REQ-ANI-014` |

## 6. State machine commands

### cmd:animstate.create — Create a machine with its entry state

- **Satisfies:** REQ-ANI-034, REQ-ANI-035
- **Gating:** REQ-ANI-034, REQ-ANI-035, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_machines_per_binding, limit.max_state_name_bytes, limit.min_speed_permille, limit.max_speed_permille
- **Payload:** `AnimstateCommand::Create` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: MachineName, state: StateName, clip: Id<Clip>, speed_permille: u32 }`.
- **Result:** `Id<AnimStateMachine>` (`asm_`). The new state is the entry.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found; `err:animstate.clip_missing`; `err:animstate.limit_exceeded` (machines per binding, `MAX_MACHINES_PER_BINDING` = 16); `err:animstate.invalid_name` (machine or state name); `err:animstate.speed_invalid`.
- **Undo:** One step removes the machine.
- **Surfaces:** MCP `animstate_create`; CLI `eidovra animstate create`; UI `ui:panel.properties` (State machines section, Add machine).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ clip.exists(State, Document, Clip)` | `err:animstate.clip_missing` | `REQ-ANI-034` |
| 8 | `array.len(machines(binding_of(State, Document, Asset))) >= limit.max_machines_per_binding` | `err:animstate.limit_exceeded` | `REQ-ANI-034`, `REQ-ANI-054` |
| 9 | `(\+ name.ok(Name, limit.max_state_name_bytes)) or (\+ name.ok(StateArg, limit.max_state_name_bytes))` | `err:animstate.invalid_name` | `REQ-ANI-034` |
| 10 | `SpeedPermille < limit.min_speed_permille or SpeedPermille > limit.max_speed_permille` | `err:animstate.speed_invalid` | `REQ-ANI-035`, `REQ-ANI-054` |
| 11 | `true` | `ok(animstate.created_state(State, Replica, Document, Asset, Name, StateArg, Clip, SpeedPermille), animstate.machine_id(State, Replica), [])` | `REQ-ANI-034`, `REQ-ANI-035` |

In this table the payload field `state` (the entry state's name) is the variable `StateArg`, because `State` is the application state.

### cmd:animstate.delete — Delete a machine

- **Satisfies:** REQ-ANI-034
- **Gating:** REQ-ANI-034
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::Delete` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> }`.
- **Result:** `()`. If the machine is the base, the base is cleared and its runtime removed in the same step.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found.
- **Undo:** One step restores the machine and the base.
- **Surfaces:** MCP `animstate_delete`; CLI `eidovra animstate delete`; UI `ui:panel.properties` (delete machine).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `true` | `ok(animstate.deleted_state(State, Document, Asset, Machine), unit, [])` | `REQ-ANI-034` |

### cmd:animstate.set_base — Make a machine the base class

- **Satisfies:** REQ-ANI-034, REQ-ANI-036
- **Gating:** REQ-ANI-034, REQ-ANI-036
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::SetBase` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.invalid_machine` (the machine's validation fails: no entry, a missing clip, or a condition of the wrong kind).
- **Undo:** One step restores the previous base. When the document has a playback, its base runtime is replaced by `MachineRuntime::initial` of the new base (time.md §5.3, ADR-0666); the next tick steps that runtime. With no playback, nothing else changes.
- **Surfaces:** MCP `animstate_set_base`; CLI `eidovra animstate base`; UI `ui:panel.properties` (Base machine selector).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `\+ animstate.machine_valid(State, Document, Asset, Machine)` | `err:animstate.invalid_machine` | `REQ-ANI-036` |
| 9 | `true` | `ok(animstate.base_set_state(State, Document, Asset, Machine), unit, [])` | `REQ-ANI-034`, `REQ-ANI-036`, `ADR-0666` |

`animstate.base_set_state` sets the base to `Machine`; when the document has a playback its base runtime becomes `MachineRuntime::initial` of the new base (time.md section 5.3, ADR-0666) and its state, playhead and `last_tick` are kept; with no playback nothing else changes. No further code applies while the playback is `Playing` or `Paused`.

### cmd:animstate.clear_base — Remove the base class

- **Satisfies:** REQ-ANI-034
- **Gating:** REQ-ANI-034
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::ClearBase` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found.
- **Undo:** One step restores the base.
- **Surfaces:** MCP `animstate_clear_base`; CLI `eidovra animstate base --clear`; UI `ui:panel.properties` (Base machine selector, None).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `true` | `ok(animstate.base_cleared_state(State, Document, Asset), unit, [])` | `REQ-ANI-034` |

### cmd:animstate.add_state — Add a state

- **Satisfies:** REQ-ANI-034
- **Gating:** REQ-ANI-034, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_states_per_machine, limit.min_speed_permille, limit.max_speed_permille
- **Payload:** `AnimstateCommand::AddState` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName, clip: Id<Clip>, speed_permille: u32, cycle_offset: TimeUs }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.state_exists`; `err:animstate.clip_missing`; `err:animstate.limit_exceeded` (`MAX_STATES_PER_MACHINE` = 256); `err:animstate.speed_invalid`; `err:animstate.cycle_offset_invalid` (outside `0..=duration` of the clip).
- **Undo:** One step removes the state.
- **Surfaces:** MCP `animstate_add_state`; CLI `eidovra animstate state add`; UI `ui:panel.properties` (States list, Add state).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `machine.has_state(State, Document, Asset, Machine, StateArg)` | `err:animstate.state_exists` | `REQ-ANI-034` |
| 9 | `\+ clip.exists(State, Document, Clip)` | `err:animstate.clip_missing` | `REQ-ANI-034` |
| 10 | `array.len(states(machine_of(State, Document, Asset, Machine))) >= limit.max_states_per_machine` | `err:animstate.limit_exceeded` | `REQ-ANI-034`, `REQ-ANI-054` |
| 11 | `SpeedPermille < limit.min_speed_permille or SpeedPermille > limit.max_speed_permille` | `err:animstate.speed_invalid` | `REQ-ANI-035`, `REQ-ANI-054` |
| 12 | `CycleOffset < 0 or CycleOffset > clip_duration(State, Document, Clip)` | `err:animstate.cycle_offset_invalid` | `REQ-ANI-035` |
| 13 | `true` | `ok(animstate.state_added_state(State, Document, Asset, Machine, StateArg, Clip, SpeedPermille, CycleOffset), unit, [])` | `REQ-ANI-034` |

The payload field `state` is the variable `StateArg` in this table.

### cmd:animstate.remove_state — Remove a state and its transitions

- **Satisfies:** REQ-ANI-034
- **Gating:** REQ-ANI-034
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::RemoveState` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.state_not_found`; `err:animstate.entry_state` (the state is the entry); `err:animstate.in_use` (a playback runtime of the document has the state as `current` or as `fade.from`; time.md §5.3, AC-ANI-034.3).
- **Undo:** One step restores the state and every transition it removed.
- **Surfaces:** MCP `animstate_remove_state`; CLI `eidovra animstate state remove`; UI `ui:panel.properties` (States list, Remove).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `\+ machine.has_state(State, Document, Asset, Machine, StateArg)` | `err:animstate.state_not_found` | `REQ-ANI-034` |
| 9 | `machine.entry(State, Document, Asset, Machine) == StateArg` | `err:animstate.entry_state` | `REQ-ANI-034` |
| 10 | `runtime.uses_state(State, Document, Machine, StateArg)` | `err:animstate.in_use` | `REQ-ANI-034`, `AC-ANI-034.3` |
| 11 | `true` | `ok(animstate.state_removed_state(State, Document, Asset, Machine, StateArg), unit, [])` | `REQ-ANI-034` |

The payload field `state` is the variable `StateArg` in this table. `animstate.state_removed_state` removes the state and every transition from or to it.

### cmd:animstate.set_state — Change a state's clip, speed or cycle offset

- **Satisfies:** REQ-ANI-034, REQ-ANI-035
- **Gating:** REQ-ANI-034, REQ-ANI-035, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.min_speed_permille, limit.max_speed_permille
- **Payload:** `AnimstateCommand::SetState` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, state: StateName, clip: Id<Clip>, speed_permille: u32, cycle_offset: TimeUs }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.state_not_found`; `err:animstate.clip_missing`; `err:animstate.speed_invalid`; `err:animstate.cycle_offset_invalid` (outside `0..=duration` of the new clip); `err:animstate.exit_time_invalid` (an `AtTime` exit of a transition from this state beyond the new clip's duration).
- **Undo:** One step restores the previous fields.
- **Surfaces:** MCP `animstate_set_state`; CLI `eidovra animstate state set`; UI `ui:panel.properties` (state fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `\+ machine.has_state(State, Document, Asset, Machine, StateArg)` | `err:animstate.state_not_found` | `REQ-ANI-034` |
| 9 | `\+ clip.exists(State, Document, Clip)` | `err:animstate.clip_missing` | `REQ-ANI-034` |
| 10 | `SpeedPermille < limit.min_speed_permille or SpeedPermille > limit.max_speed_permille` | `err:animstate.speed_invalid` | `REQ-ANI-035`, `REQ-ANI-054` |
| 11 | `CycleOffset < 0 or CycleOffset > clip_duration(State, Document, Clip)` | `err:animstate.cycle_offset_invalid` | `REQ-ANI-035` |
| 12 | `state.exit_beyond(State, Document, Asset, Machine, StateArg, Clip)` | `err:animstate.exit_time_invalid` | `REQ-ANI-034`, `REQ-ANI-035` |
| 13 | `true` | `ok(animstate.state_set_state(State, Document, Asset, Machine, StateArg, Clip, SpeedPermille, CycleOffset), unit, [])` | `REQ-ANI-034`, `REQ-ANI-035` |

The payload field `state` is the variable `StateArg` in this table. A replacement keeps the number of states, so the state-count limit (`err:animstate.limit_exceeded`, `MAX_STATES_PER_MACHINE`) is not tested by this command; it applies to `cmd:animstate.add_state` only.

### cmd:animstate.add_param — Declare a parameter

- **Satisfies:** REQ-ANI-035
- **Gating:** REQ-ANI-035, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_params_per_machine, limit.max_state_name_bytes
- **Payload:** `AnimstateCommand::AddParam` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName, kind: StateParamKind, default: StateParamValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.param_exists`; `err:animstate.param_type_mismatch` (default kind differs from `kind`); `err:animstate.limit_exceeded` (`MAX_PARAMS_PER_MACHINE` = 64); `err:animstate.param_invalid` (name grammar, non-finite float default).
- **Undo:** One step removes the parameter.
- **Surfaces:** MCP `animstate_add_param`; CLI `eidovra animstate param add`; UI `ui:panel.properties` (Parameters list, Add).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `machine.has_param(State, Document, Asset, Machine, Name)` | `err:animstate.param_exists` | `REQ-ANI-035` |
| 9 | `param.value_kind(Default) \== Kind` | `err:animstate.param_type_mismatch` | `REQ-ANI-035` |
| 10 | `array.len(params(machine_of(State, Document, Asset, Machine))) >= limit.max_params_per_machine` | `err:animstate.limit_exceeded` | `REQ-ANI-035`, `REQ-ANI-054` |
| 11 | `(\+ name.ok(Name, limit.max_state_name_bytes)) or (\+ param.value_finite(Default))` | `err:animstate.param_invalid` | `REQ-ANI-035` |
| 12 | `true` | `ok(animstate.param_added_state(State, Document, Asset, Machine, Name, Kind, Default), unit, [])` | `REQ-ANI-035` |

### cmd:animstate.remove_param — Remove a parameter

- **Satisfies:** REQ-ANI-035
- **Gating:** REQ-ANI-035
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::RemoveParam` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.param_not_found`; `err:animstate.param_in_use` (details: the transitions whose conditions name it).
- **Undo:** One step restores the parameter.
- **Surfaces:** MCP `animstate_remove_param`; CLI `eidovra animstate param remove`; UI `ui:panel.properties` (Parameters list, Remove).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `\+ machine.has_param(State, Document, Asset, Machine, Name)` | `err:animstate.param_not_found` | `REQ-ANI-035` |
| 9 | `machine.transitions_naming_param(State, Document, Asset, Machine, Name) \== []` | `err:animstate.param_in_use` | `REQ-ANI-035` |
| 10 | `true` | `ok(animstate.param_removed_state(State, Document, Asset, Machine, Name), unit, [])` | `REQ-ANI-035` |

### cmd:animstate.set_transition — Create or replace a transition

- **Satisfies:** REQ-ANI-036, REQ-ANI-037, REQ-ANI-038, REQ-ANI-039, REQ-ANI-035
- **Gating:** REQ-ANI-036, REQ-ANI-037, REQ-ANI-038, REQ-ANI-039, REQ-ANI-035, REQ-ANI-054
- **Effects:** none
- **Limits:** limit.max_crossfade_us, limit.max_conditions_per_transition, limit.max_transitions_per_machine
- **Payload:** `AnimstateCommand::SetTransition` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, from: StateName, to: StateName, duration: TimeUs, exit: ExitRule, conditions: Vector<Condition>, priority: u16 }`.
- **Result:** `()`. Creates the transition if the pair `(from, to)` is absent, else replaces it.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.state_not_found` (either end); `err:animstate.self_transition` (`from == to`, ADR-0666); `err:animstate.crossfade_invalid` (`duration` outside `0..=MAX_CROSSFADE_US`); `err:animstate.condition_invalid` (operator or value not allowed for the kind, or more than 16 conditions); `err:animstate.param_not_found`; `err:animstate.param_type_mismatch`; `err:animstate.exit_time_invalid` (`AtTime(t)` with `t` outside `0..=` the source clip's duration); `err:animstate.limit_exceeded` (transitions per machine, 1024).
- **Undo:** One step restores the previous transition or removes the new one.
- **Surfaces:** MCP `animstate_set_transition`; CLI `eidovra animstate transition set`; UI `ui:panel.properties` (Transitions list, edit).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `(\+ machine.has_state(State, Document, Asset, Machine, From)) or (\+ machine.has_state(State, Document, Asset, Machine, To))` | `err:animstate.state_not_found` | `REQ-ANI-036` |
| 9 | `From == To` | `err:animstate.self_transition` | `REQ-ANI-036`, `ADR-0666` |
| 10 | `Duration < 0 or Duration > limit.max_crossfade_us` | `err:animstate.crossfade_invalid` | `REQ-ANI-037`, `REQ-ANI-054` |
| 11 | `array.len(Conditions) > limit.max_conditions_per_transition or condition.shape_invalid(Conditions)` | `err:animstate.condition_invalid` | `REQ-ANI-038`, `REQ-ANI-054` |
| 12 | `condition.names_missing_param(State, Document, Asset, Machine, Conditions)` | `err:animstate.param_not_found` | `REQ-ANI-038` |
| 13 | `condition.param_kind_mismatch(State, Document, Asset, Machine, Conditions)` | `err:animstate.param_type_mismatch` | `REQ-ANI-038` |
| 14 | `exit.at_time_out_of_range(State, Document, Asset, Machine, From, Exit)` | `err:animstate.exit_time_invalid` | `REQ-ANI-039` |
| 15 | `(\+ machine.has_transition(State, Document, Asset, Machine, From, To)) and array.len(transitions(machine_of(State, Document, Asset, Machine))) >= limit.max_transitions_per_machine` | `err:animstate.limit_exceeded` | `REQ-ANI-036`, `REQ-ANI-054` |
| 16 | `true` | `ok(animstate.transition_set_state(State, Document, Asset, Machine, From, To, Duration, Exit, Conditions, Priority), unit, [])` | `REQ-ANI-036`, `REQ-ANI-037`, `REQ-ANI-038`, `REQ-ANI-039`, `REQ-ANI-035` |

### cmd:animstate.remove_transition — Remove a transition

- **Satisfies:** REQ-ANI-036
- **Gating:** REQ-ANI-036
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::RemoveTransition` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, from: StateName, to: StateName }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:document.not_open, err:asset.not_found, err:anim.not_found, err:animstate.not_found; `err:animstate.transition_not_found`.
- **Undo:** One step restores the transition.
- **Surfaces:** MCP `animstate_remove_transition`; CLI `eidovra animstate transition remove`; UI `ui:panel.properties` (Transitions list, Remove).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-ANI-007` |
| 6 | `\+ binding.exists(State, Document, Asset)` | `err:anim.not_found` | `REQ-ANI-007` |
| 7 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-034` |
| 8 | `\+ machine.has_transition(State, Document, Asset, Machine, From, To)` | `err:animstate.transition_not_found` | `REQ-ANI-036` |
| 9 | `true` | `ok(animstate.transition_removed_state(State, Document, Asset, Machine, From, To), unit, [])` | `REQ-ANI-036` |

### cmd:animstate.set_param — Set a runtime parameter value

- **Satisfies:** REQ-ANI-035, REQ-ANI-038
- **Gating:** REQ-ANI-035, REQ-ANI-038
- **Effects:** none
- **Limits:** none
- **Payload:** `AnimstateCommand::SetParam` — `{ document: Id<Document>, asset: Id<Asset>, machine: Id<AnimStateMachine>, name: StateParamName, value: StateParamValue }`.
- **Result:** `()`.
- **Errors:** `err:anim.document_not_open`; `err:animstate.not_found`; `err:animstate.param_not_found`; `err:animstate.param_type_mismatch`; `err:animstate.param_invalid` (non-finite float; `Trigger(false)` is not a valid set, use the trigger's own consumption); `err:animstate.playback_missing` (the document has no playback of `asset`, ADR-0666).
- **Undo:** None (session state). The value is stored in the base runtime of the playback of `asset`. No value is kept outside a playback.
- **Surfaces:** MCP `animstate_set_param`; CLI `eidovra animstate set`; UI `ui:panel.viewport` (parameter test controls), `ui:panel.properties` (live parameter values).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.document_open(State, Document)` | `err:anim.document_not_open` | `REQ-ANI-013` |
| 2 | `\+ asset.has_machine(State, Document, Asset, Machine)` | `err:animstate.not_found` | `REQ-ANI-035` |
| 3 | `\+ machine.has_param(State, Document, Asset, Machine, Name)` | `err:animstate.param_not_found` | `REQ-ANI-035` |
| 4 | `param.value_kind(Value) \== machine.param_kind(State, Document, Asset, Machine, Name)` | `err:animstate.param_type_mismatch` | `REQ-ANI-035` |
| 5 | `(\+ param.value_finite(Value)) or Value == Trigger(false)` | `err:animstate.param_invalid` | `REQ-ANI-035` |
| 6 | `\+ playback.of_asset(State, Document, Asset)` | `err:animstate.playback_missing` | `REQ-ANI-038`, `ADR-0666` |
| 7 | `true` | `ok(animstate.param_set_state(State, Document, Asset, Machine, Name, Value), unit, [])` | `REQ-ANI-035`, `REQ-ANI-038` |

## 7. Coverage note

Requirements covered by these commands are listed in `Satisfies`. Undo, playback and session semantics are normative in
[time.md](time.md) and [state-machine.md](state-machine.md); this file names them without restating the formulas.

## 8. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. The shared gates of `clip-commands.md` section 1 are the first rows of every table that names a document, a clip or an asset: the project gate is the pair `err:project.not_found` then `err:validate.project_not_open` (AC-ARCH-160.1), then `err:document.not_found`, then, where the command names an asset, `err:asset.not_found` and, where it needs a binding, `err:anim.not_found` (section 1 of this file). The playback commands have the gate `err:anim.document_not_open` and, where they need a playback, `err:anim.no_playback`. The payload field `state` of the `animstate` commands is the variable `State_` or `StateName`, because `State` is the application state.

The decisions the tables state, by the owner rules of ADR-1160 and the chosen options of WG-6704:

- **History.** Every document command of this file changes one document, and the transition appends its history entry after success (ADR-1171, decision D1); no row lists a history effect. The playback and runtime commands (`anim.play` to `anim.set_speed`, `animstate.set_param`) and `anim.bake`, which only starts a job, emit no Store.
- **Order of failing checks.** The rows follow the gates of section 1, then the order of the `Errors` field (the order decided for `cmd:sprite.create`), except where the text of the section states another order.
- **Layer speed.** A `speed_permille` outside `1..=8000` is `err:anim.speed_invalid` (`limits.md`, AC-ANI-054.6), tested after the source check. A source that is not a clip takes speed 1000 and offset 0; any other value is `err:anim.layer_source_invalid`.
- **State replacement.** `cmd:animstate.set_state` replaces the fields of an existing state, so the number of states does not change; the state-count limit (`err:animstate.limit_exceeded`) is tested by `cmd:animstate.add_state` only.