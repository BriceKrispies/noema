# Animation model: clips, channels, targets, keys, events

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §3 (document composition), §6 (ids),
§7.1 (units), §9.2 (ANI types), §10 (numerics). Time types and sampling are in [time.md](time.md); curve evaluation
is in [curves.md](curves.md); layers and conflicts are in [blending.md](blending.md).

ANI unifies every kind of animation as one data model. A **clip** is a finite timeline of **channels**. Each
channel drives one typed **target** (a property of a node, bone, component, sprite, material, generator or IK
chain) from one **driver**: a list of keyframes, a procedural function, or a recorded physics track. Frame-by-frame
pixel animation is the channel kind `ChannelTarget::SpriteFrame` with step curves; skeletal, keyframe, procedural,
physics-driven and morph animation are channels with other targets or drivers. There is no second representation
of any of them.

## 1. Types

### type:TimeUs

- **Owner:** ANI

Timeline time in microseconds. Full semantics (ranges, conversion from sprite milliseconds, sampling) are in
[time.md](time.md) §1.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct TimeUs(pub i64);

pub const MAX_CLIP_DURATION_US: i64 = 3_600_000_000;   // 1 hour
pub const MAX_PLAYHEAD_US: i64 = 86_400_000_000;       // 24 hours
```

### type:ClipName

- **Owner:** ANI

```rust
pub struct ClipName(pub SmolStr);   // 1..=128 bytes UTF-8, no control characters U+0000..U+001F, U+007F
```

### type:ChannelName

- **Owner:** ANI

```rust
pub struct ChannelName(pub SmolStr);   // 1..=128 bytes UTF-8, no control characters; unique within the clip
```

### type:Clip

- **Owner:** ANI

A finite, named timeline. Clips are document objects (`Document::clips`, contracts §3); a clip is referenced by
bindings and layers in the same document and is never owned by one asset, so one clip can drive several assets
through retargeting ([retarget-onion-playback.md](retarget-onion-playback.md) §1).

```rust
pub struct Clip {
    pub id: Id<Clip>,                              // prefix clp_
    pub name: ClipName,
    pub duration: TimeUs,                          // 1 ..= MAX_CLIP_DURATION_US
    pub loop_mode: LoopMode,
    pub additive_ref: TimeUs,                      // 0 ..= duration; reference time for additive use (blending.md §4)
    pub channels: OrdMap<Id<Channel>, Channel>,    // iteration order = id order
    pub events: OrdMap<Id<AnimEvent>, AnimEvent>,
    pub instances: Vector<ClipInstance>,            // unified-timeline.md §5: nested clips, list order = blend order
    pub markers: OrdMap<Id<TimelineMarker>, TimelineMarker>,   // markers-audio.md §2: inert timeline markers
    pub audio: Vector<AudioPlacement>,              // markers-audio.md §2: audio placed on the clip
}
```

### type:LoopMode

- **Owner:** ANI

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LoopMode {
    Once,        // playback holds the last value at and after duration
    Loop,        // time wraps modulo duration
    PingPong,    // time runs forward then backward over a period of 2 × duration
}
```

### type:Channel

- **Owner:** ANI

```rust
pub struct Channel {
    pub id: Id<Channel>,                  // prefix chn_
    pub name: ChannelName,
    pub target: ChannelTarget,
    pub enabled: bool,                    // a disabled channel contributes nothing and keeps its data
    pub driver: ChannelDriver,
}
```

### type:ChannelDriver

- **Owner:** ANI

Exactly one driver per channel. The variant is the only way a channel's values are produced.

```rust
pub enum ChannelDriver {
    Keys(Vector<Keyframe>),              // strictly increasing Keyframe::time (INV-ANI-003); may be empty (inactive)
    Procedural(ProceduralDriver),        // function of clip time; drivers.md §1
    Recorded(RecordedDriver),            // baked keys of a PHY BakedChannels object; drivers.md §2
}
```

### type:Keyframe

- **Owner:** ANI

A value at a time, and the rule for the segment from this key to the next key of the same channel.

```rust
pub struct Keyframe {
    pub id: Id<Keyframe>,                 // prefix kfr_
    pub time: TimeUs,                     // 0 ..= clip duration
    pub value: ChannelValue,              // kind equals the target's ValueKind (INV-ANI-005)
    pub curve: AnimCurve,                 // segment from this key to the next key; the last key's curve is unused
    pub tangents: TangentMode,            // in/out handles of this key; used only when a Bezier segment touches it
}
```

### type:AnimCurve

- **Owner:** ANI

Segment interpolation. It is a value embedded in `Keyframe`, not an identified entity; the prefix row `crv` in
`data-model/prefixes.md` is unused by ANI (see `_interfaces.md`, contract issue CI-ANI-02).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AnimCurve {
    Constant,     // the segment takes the value of its starting key (step); allowed for every ValueKind
    Linear,       // lerp for Scalar, Vec3, Color; slerp for Quat (blending.md §2); not for Bool, Int, Frame
    Bezier,       // cubic Bezier in (time, value) space; allowed for Scalar, Vec3, Color only (curves.md §2)
}
```

#### Export variant names (normative, DEF-ANI-R1-675)

The engine export format (EXP) encodes these names with its own spellings. The mapping below is one-to-one and total over
the ANI variants. EXP is asked to cite this table (DEF-EXP-R2-584, open; export/_interfaces.md, Contract issue 9), and it does not rename ANI's variants until it does.

| ANI variant | Export (ERF) name |
|---|---|
| `AnimCurve::Constant` | `Step` |
| `AnimCurve::Linear` | `Linear` |
| `AnimCurve::Bezier` | `Bezier` |
| `LoopMode::Once` | `Once` |
| `LoopMode::Loop` | `Loop` |
| `LoopMode::PingPong` | `PingPong` |

### type:TangentMode

- **Owner:** ANI

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum TangentMode {
    Auto,            // handles derived from neighbouring keys (curves.md §3.1); never stored
    Flat,            // both handles horizontal (slope 0); never stored
    Linear,          // handles point at the neighbouring keys (curves.md §3.2); never stored
    Free(Handles),   // explicit handles stored in the key
}

#[derive(Clone, Debug, PartialEq)]
pub struct Handles {
    pub incoming: TangentHandle,   // dt <= 0; governs the segment ending at this key
    pub outgoing: TangentHandle,   // dt >= 0; governs the segment starting at this key
}

#[derive(Clone, Debug, PartialEq)]
pub struct TangentHandle {
    pub dt: TimeUs,                // time offset from the key, integer microseconds (entered values are rounded half-even); |dt| bounded by the segment (curves.md §2.3; ADR-0662)
    pub dv: ValueDelta,            // value offset from the key, same kind as the key's value
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ValueDelta {
    Scalar(f64),
    Vec3(Vec3),
    Color([f64; 4]),   // offset in encoded units (a difference, never a colour value): not clamped, not rounded
}
```

### type:ValueKind

- **Owner:** ANI

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ValueKind { Scalar, Vec3, Quat, Color, Bool, Int, Frame }
```

### type:ChannelValue

- **Owner:** ANI

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ChannelValue {
    Scalar(f64),                 // finite; never NaN or infinity (contracts §10 rule 4)
    Vec3(Vec3),                  // components finite; metres, radians, dimensionless per the target
    Quat(Quat),                  // finite, | |q| − 1 | <= GEO_EPS_UNIT (1e-12, GEO; Quat key rule of retarget-onion-playback.md §1.1); sign is significant
    Color([u8; 4]),              // encoded 0 ..= 255 per channel, straight alpha (contracts §7.1, §11); integers only (curves.md §2.3)
    Bool(bool),
    Int(i32),                    // sprite opacity uses 0 ..= 255 (validated by the target rule, this file §1 and REQ-ANI-004)
    Frame(Id<Frame>),            // the key value is a frame id (Id<Frame>) of a frame of the bound sprite; step only
}

impl ChannelValue {
    pub fn kind(&self) -> ValueKind;   // exhaustive match, no wildcard arm
}
```

### type:TransformPart

- **Owner:** ANI

Parts of a node transform (`ChannelTarget::NodeTransform`).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum TransformPart { Translation, Rotation, Scale }   // Vec3, Quat, Vec3
```

### type:BonePart

- **Owner:** ANI

Parts of a bone transform (`ChannelTarget::BoneTransform`). A bone has no scale: `BonePose` carries only rotation and
bone-local translation (rigging/data-structures.md §5.1, ADR-0555), so the variant set is closed at these two. A serialized
`BoneTransform` whose part is not one of them is refused at decoding with `err:clip.target_invalid` (reason
`bone_scale_unsupported` for a scale part).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum BonePart { Translation, Rotation }   // Vec3 (bone-local), Quat
```

### type:ChannelParamName

- **Owner:** ANI

A parameter path naming a property inside an owner's object (component, material, generator). ANI validates the
grammar only; the owner validates existence and the value kind through its parameter descriptor.

```rust
pub struct ChannelParamName(pub SmolStr);   // 1..=64 bytes; [a-z][a-z0-9_.:]*; "morph:<name>" is the morph weight form, valid only on ComponentParameter (see Morph weights below)
```

### Driver shape per value kind (normative)

The driver of a channel must have the shape its target's value kind allows (ADR-0667). Any other pairing is refused with
`err:clip.driver_kind_mismatch` at `clip.set_driver`, `anim.layer_add` and `anim.layer_set`, and rule R-ANI-13 checks it on
every stored clip and layer.

| Value kind of the target | `Keys` | `Procedural` | `Recorded` |
|---|---|---|---|
| Scalar (`IkTarget::Weight`, `ComponentParameter` of kind Scalar, `MaterialParameter`, `GeneratorParameter`, morph weights) | yes | `Sine`, `Noise` | `Scalar` |
| Vec3 (`NodeTransform` `Translation` and `Scale`, `BoneTransform` `Translation`, `IkTarget::Position`, Vec3 parameters) | yes | `Components` | `Vec3` |
| Quat (`NodeTransform` and `BoneTransform` `Rotation`) | yes | `Euler` | `Quat` |
| Color | yes | no | no |
| Bool, Int, Frame | yes (step curves only) | no | no |

A `Euler` driver holds three `Sine` or `Noise` elements for the angles `a` (x), `b` (y) and `c` (z) and gives
`q = q_z(c) ⊗ q_y(b) ⊗ q_x(a)`, normalized; each `q_axis(θ)` is `(sin(θ/2) on the axis, cos(θ/2))` with `sin` and `cos`
from the transcendental functions of contracts §10 rule 3. A `Quat` recorded driver reads components 0 to 3 of a `Rotation` baked channel and normalizes the result.

### type:ChannelTarget

- **Owner:** ANI

The typed path to an animatable property. Targets are ordered (`Ord`) so `AnimOutput` maps are deterministic.
The variant set is closed; adding a variant is an ANI decision with an ADR (the four variants of ADR-1300 and the two of ADR-1511 are defined in unified-timeline.md §4 and complete the enum to 14).

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ChannelTarget {
    NodeTransform { node: Id<Node>, part: TransformPart },                                  // DATA node of the binding's asset
    BoneTransform { bone: BoneId, part: BonePart },                                         // RIG bone of the asset's skeleton
    ComponentParameter { node: Id<Node>, component: ComponentKey, param: ChannelParamName },// DATA component payload parameter
    SpriteFrame { sprite: Id<Sprite> },                                                     // ASE: key values are frame ids (Id<Frame>) of the sprite; step only
    SpriteLayerProperty { sprite: Id<Sprite>, layer: Id<Layer>, property: LayerProperty },  // ASE layer visibility or opacity
    MaterialParameter { material: Id<Material>, param: ChannelParamName },                  // ART material parameter
    GeneratorParameter { instance: Id<GeneratorInstance>, param: ChannelParamName },        // SYN generator parameter
    IkTarget { chain: Id<IkChain>, part: IkTargetPart },                                    // RIG IK chain target position or weight
    // Added by ADR-1300 and ADR-1511 (unified-timeline.md §4): LayerTransform, EffectParameter, SlotAttachment, ConstraintInfluence, LightingParameter, SceneObject
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum LayerProperty { Visible, Opacity }

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum IkTargetPart { Position, Weight }
```

### Morph weights (normative)

A morph weight is the `ComponentParameter` target `{ node, component, param: "morph:<name>" }`. The owner of the morph
descriptor is the component payload of DATA (`ParamDescriptor`), which declares the parameter as kind `Scalar` with range
`[0, 1]`. A `morph:` name on any other target, or a name the component does not declare, is refused with
`err:clip.target_invalid`. A key whose value is outside the declared range is refused with `err:key.value_invalid`
(reason `outside_descriptor_range`). ANI does not interpret the morph; it only blends and samples the weight (ADR-0667).

### type:AnimEvent

- **Owner:** ANI

A named marker at a clip time. Events fire during forward playback only (time.md §5); they never change a value.

```rust
pub struct AnimEvent {
    pub id: Id<AnimEvent>,            // prefix aev_
    pub time: TimeUs,                 // 0 ..= duration
    pub name: EventName,              // 1..=64 bytes, [a-z][a-z0-9_]*
    pub payload: EventPayload,
}

pub struct EventName(pub SmolStr);

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum EventPayload { None, Int(i64), Text(SmolStr) }   // Text: 0..=256 bytes, no control characters
```

### type:AnimationBinding

- **Owner:** ANI

The `Component::AnimationBinding` payload (DATA components.md §1). Stored on the root node of an asset, so each
asset has at most one binding (`ComponentKey` uniqueness per node). It holds everything that animates that asset
at run time, and nothing that is shared: clips live in the document.

```rust
pub struct AnimationBinding {
    pub base: Option<Id<AnimStateMachine>>,                       // base-class output (blending.md §1); must be in machines
    pub machines: OrdMap<Id<AnimStateMachine>, AnimStateMachine>, // state machines of this asset (state-machine.md); only the base machine is run (ADR-0666)
    pub layers: Vector<AnimLayer>,                                // list order is the layer index (blending.md §3)
}
```

Its payload validation (`validate.asset`, DATA) is listed in [tests.md](tests.md) rules set R-ANI.

## 2. Requirements

### REQ-ANI-001 — One channel model for every animation kind

- **Statement:** Every animation kind, frame-by-frame sprite animation, skeletal and node transforms, keyframed and procedural values, physics-driven values, morph weights, component and material parameters, generator parameters and IK targets, is represented as a `Channel` with one `ChannelTarget` and one `ChannelDriver`. No other animation container exists in the document or the asset.
- **Priority:** must

#### AC-ANI-001.1 — Every target variant is representable

- **Criterion:** The `ChannelTarget` enum has exactly 14 variants (section 1 and unified-timeline.md §4: the <!--n:variants:ChannelTarget@animation/model.md-->8 of section 1 and the <!--n:variants:ChannelTarget@animation/unified-timeline.md-->6 appended, `LayerTransform`, `EffectParameter`, `SlotAttachment`, `ConstraintInfluence`, `LightingParameter`, `SceneObject`). For each variant, one `Channel` with a `Keys` driver round-trips through canonical encoding and JSON with zero differences (`PartialEq`).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [each_variant(channel_target, 12, channel(Keys()))].
forward := [canonical_encode, json_encode].
backward := [canonical_decode, json_decode].
expect := [variant_count == 12, decoded == original].
```

#### AC-ANI-001.2 — Frame-by-frame sprite animation uses the channel model

- **Criterion:** A sprite animation of 8 frames created by `clip.create_from_tag` (`clip-commands.md`) yields exactly one `SpriteFrame` channel with 8 keys and no other channel, and `anim.evaluate` at the times of its keys returns the frame of that key for 100 % of 8,000 sampled times.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? Which 8,000 times are sampled: random times across the clip's duration, or the 8 key times repeated? The text names only the key times, and eight of them cannot give 8,000 distinct sampled times, so the sample set is not stated.

### REQ-ANI-002 — Clips are document objects with bounded timelines

- **Statement:** A clip is an entry of `Document::clips`, identified by `Id<Clip>`, with a duration in `1..=MAX_CLIP_DURATION_US` microseconds, and it may be referenced by bindings and layers of its own document only.
- **Priority:** must

#### AC-ANI-002.1 — Duration range is enforced

- **Criterion:** `clip.create` with duration 0 or greater than 3,600,000,000 is refused with `err:clip.duration_invalid`; durations 1 and 3,600,000,000 are accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:clip.create(0) == Err("clip.duration_invalid"))
        & all(D, i64, (holds(D > limit.max_clip_duration_us) => holds(cmd:clip.create(D) == Err("clip.duration_invalid"))))
        & holds(is_ok(cmd:clip.create(1)) and is_ok(cmd:clip.create(limit.max_clip_duration_us))).
evidence := [concrete, universal, concrete].
```

#### AC-ANI-002.2 — Cross-document clip references are refused

- **Criterion:** An `AnimLayer` or `AnimState` naming a clip of another document is refused with `err:anim.layer_source_invalid` or `err:animstate.clip_missing`; 100 % of 1,000 generated cases refused.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, cross_document_layer_case, holds(cmd:anim.layer_add(C) == Err("anim.layer_source_invalid")))
        & all(C, cross_document_state_case, holds(cmd:animstate.add_state(C) == Err("animstate.clip_missing"))).
evidence := [sampled(gen.CrossDocumentLayerCase, 1000), sampled(gen.CrossDocumentStateCase, 1000)].
```

#### AC-ANI-002.3 — Set timing cannot strand state references

- **Criterion:** `clip.set_timing` that would put a state's `cycle_offset` or an `AtTime` exit of a transition from that state beyond the new duration returns `err:clip.duration_below_reference` in 100 % of 1,000 generated cases and changes nothing; the same change with no such reference is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, set_timing_case, (holds(timing_strands_reference(S)) => holds(cmd:clip.set_timing(S) == Err("clip.duration_below_reference") and state_unchanged(S))))
        & all(S, set_timing_case, (holds((\+ timing_strands_reference(S))) => holds(is_ok(cmd:clip.set_timing(S))))).
evidence := [sampled(gen.SetTimingCase, 1000), universal].
```

### REQ-ANI-003 — Each channel has exactly one driver and valid keys

- **Statement:** A channel's values come from exactly one `ChannelDriver` variant. A `Keys` driver lists keyframes sorted by strictly increasing time (INV-ANI-003).
- **Priority:** must

#### AC-ANI-003.1 — Keys stay strictly ordered

- **Criterion:** For 10,000 random insert, move and delete sequences on one channel, the key list is strictly increasing in `time` after every command (zero violations), and `key.insert` at an occupied time returns `err:key.time_occupied` in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, key_sequence_case, holds(channel_keys_strictly_increasing_after_each(Q)))
        & all(I, occupied_insert_case, holds(cmd:key.insert(I) == Err("key.time_occupied"))).
evidence := [sampled(gen.KeySequenceCase, 10000), universal].
```

#### AC-ANI-003.2 — Driver shape table is exhaustive

- **Criterion:** For each of the 7 value kinds and each of the 3 driver families (`Keys`, `Procedural`, `Recorded`), `clip.set_driver` accepts exactly the combinations marked in the driver shape table of model.md and refuses the rest with `err:clip.driver_kind_mismatch` (7 × 3 = 21 cases, zero accepted refusals).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, value_kind, all(F, driver_family,
        holds(clip.set_driver_result(K, F) == (clip.driver_shape_allows(K, F) -> Ok() ; Err("clip.driver_kind_mismatch"))))).
evidence := exhaustive.
```

### REQ-ANI-004 — Target value kinds are fixed by the target

- **Statement:** Every target has one `ValueKind` (or a set of allowed kinds from the owner's descriptor for owner parameters). A key's value must have that kind. A mismatch is refused.
- **Priority:** must

#### AC-ANI-004.1 — Kind table

- **Criterion:** `ChannelTarget::value_kind` returns: `NodeTransform` with `Translation` or `Scale` → `Vec3`; `NodeTransform` with `Rotation` → `Quat`; `BoneTransform` with `Translation` → `Vec3`, with `Rotation` → `Quat` (`BonePart` has no scale); `SpriteFrame` → `Frame`; `SpriteLayerProperty` with `Visible` → `Bool`, `Opacity` → `Int`; `IkTarget` with `Position` → `Vec3`, `Weight` → `Scalar`. A key of a different kind returns `err:clip.value_kind_mismatch` in 100 % of 1,000 generated cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, channel_target_shape,
        (holds(is_node_transform(T) and (part(T) == Translation() or part(T) == Scale())) => holds(target_value_kind(T) == Vec3()))
        & (holds(is_node_transform(T) and part(T) == Rotation()) => holds(target_value_kind(T) == Quat()))
        & (holds(is_bone_transform(T) and part(T) == Translation()) => holds(target_value_kind(T) == Vec3()))
        & (holds(is_bone_transform(T) and part(T) == Rotation()) => holds(target_value_kind(T) == Quat()))
        & (holds(is_sprite_frame(T)) => holds(target_value_kind(T) == Frame()))
        & (holds(is_layer_property(T) and layer_property(T) == Visible()) => holds(target_value_kind(T) == Bool()))
        & (holds(is_layer_property(T) and layer_property(T) == Opacity()) => holds(target_value_kind(T) == Int()))
        & (holds(is_ik_target(T) and ik_target_part(T) == Position()) => holds(target_value_kind(T) == Vec3()))
        & (holds(is_ik_target(T) and ik_target_part(T) == Weight()) => holds(target_value_kind(T) == Scalar())))
    & all(K, mismatched_key_case, holds(cmd:key.insert(K) == Err("clip.value_kind_mismatch"))).
evidence := [exhaustive, sampled(gen.MismatchedKey, 1000)].
```

#### AC-ANI-004.2 — Owner parameters declare their kind

- **Criterion:** For `ComponentParameter`, `MaterialParameter` and `GeneratorParameter`, the kind is the one the owner's descriptor declares (`Scalar`, `Vec3`, `Color`, `Bool` or `Int`). A descriptor kind of `Quat` or `Frame` is refused by ANI with `err:clip.target_invalid`. A parameter the owner does not know returns `err:clip.target_invalid`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [owner_parameter_kinds([ComponentParameter(), MaterialParameter(), GeneratorParameter()]), descriptor_kinds(["Scalar", "Vec3", "Color", "Bool", "Int"]), descriptor_kinds(["Quat", "Frame"]), unknown_parameter].
do := [clip.add_channel(owners, descriptor_kinds), clip.add_channel(owners, ["Quat", "Frame"]), clip.add_channel(owners, unknown_parameter)].
expect := [channel_kind == descriptor_kind, clip.add_channel(owners, ["Quat", "Frame"]) == Err("clip.target_invalid"), clip.add_channel(owners, unknown_parameter) == Err("clip.target_invalid")].
```

#### AC-ANI-004.3 — Morph weights are descriptor-checked

- **Criterion:** A `ComponentParameter` named `morph:<name>` is accepted only when the component payload declares `<name>` as kind `Scalar` with range `[0, 1]`; a key outside that range returns `err:key.value_invalid` in 100 % of 1,000 generated cases; a `morph:` name on a `NodeTransform` returns `err:clip.target_invalid`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [declared_morph("morph:<name>", Scalar(), [0.0, 1.0]), generated_keys(1000, outside_declared_range)].
do := [clip.add_channel(component_parameter("morph:<name>")), cmd:key.insert(generated_keys), clip.add_channel(node_transform_morph("morph:<name>"))].
expect := [morph_channel_accepted == true, key_insert_outcomes == Err("key.value_invalid"), node_transform_morph_outcome == Err("clip.target_invalid")].
```

### REQ-ANI-005 — A channel target is unique within a clip

- **Statement:** A clip holds at most one enabled channel per `ChannelTarget`. Two channels with the same target are refused, which removes ordering ambiguity between channels of one clip.
- **Priority:** must

#### AC-ANI-005.1 — Duplicate targets are refused

- **Criterion:** `clip.add_channel` with a target already held by another channel of the same clip returns `err:clip.duplicate_target` in 100 % of 1,000 cases; `clip.set_channel_enabled` re-enabling a duplicate returns the same error.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, duplicate_add_case, holds(cmd:clip.add_channel(C) == Err("clip.duplicate_target")))
        & all(E, reenable_duplicate_case, holds(cmd:clip.set_channel_enabled(E) == Err("clip.duplicate_target"))).
evidence := [sampled(gen.DuplicateAddCase, 1000), universal].
```

### REQ-ANI-006 — Sprite frame channels reference the bound sprite's frames

- **Statement:** A `SpriteFrame` channel's keys carry `ChannelValue::Frame` values that are frames of its `sprite`, and the channel interpolates by `AnimCurve::Constant` only.
- **Priority:** must

#### AC-ANI-006.1 — Frame keys belong to the sprite

- **Criterion:** A key whose frame id is not in the target sprite's `frame_order` is refused with `err:key.frame_invalid`; 100 % of 1,000 generated cases refused. A `Linear` or `Bezier` curve on a `Frame` key is refused with `err:key.curve_not_allowed`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, frame_key_case, (holds(frame_not_in_order(K)) => holds(cmd:key.insert(K) == Err("key.frame_invalid"))))
        & all(K, frame_curve_key_case, (holds(curve(K) == Linear() or curve(K) == Bezier()) => holds(cmd:key.insert(K) == Err("key.curve_not_allowed")))).
evidence := [sampled(gen.FrameKeyCase, 1000), universal].
```

### REQ-ANI-007 — Animation bindings belong to one asset root and target only that asset

- **Statement:** An `AnimationBinding` component is stored on the root node of one asset. Its node, bone, socket and IK targets must lie in that asset. Targets outside the asset are refused by the binding and by `anim.bind`.
- **Priority:** must

#### AC-ANI-007.1 — Cross-asset targets are refused

- **Criterion:** A channel in a clip bound to asset A whose `NodeTransform` names a node of asset B is reported by `validate.asset` (rule R-ANI-07) and refused by `anim.layer_add` with `err:anim.binding_asset_mismatch`; 100 % of 1,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, cross_asset_channel_case, holds(validate_asset_reports(C, "R-ANI-07")) & holds(cmd:anim.layer_add(C) == Err("anim.binding_asset_mismatch"))).
evidence := sampled(gen.CrossAssetChannelCase, 1000).
```

### REQ-ANI-008 — Events are ordered named markers

- **Statement:** A clip holds events at clip times. Events are ordered by `(time, id)` for every query and firing rule, and an event never changes a sampled value.
- **Priority:** must

#### AC-ANI-008.1 — Event bounds and count

- **Criterion:** Event times outside `0..=duration` return `err:clip.event_time_out_of_range`; adding the 4,097th event to one clip returns `err:clip.limit_exceeded`; 100 % of generated cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, event_time_case, (holds(event_time(E) < 0 or event_time(E) > duration(E)) => holds(cmd:clip.add_event(E) == Err("clip.event_time_out_of_range"))))
        & all(E, full_clip_event_case, (holds(event_count(E) == 4096) => holds(cmd:clip.add_event(E) == Err("clip.limit_exceeded")))).
evidence := [universal, universal].
```

#### AC-ANI-008.2 — Events never alter values

- **Criterion:** `anim.evaluate` output for a clip with 500 events equals the output for the same clip without events, for 1,000 random times (`PartialEq`, zero differences).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, event_eval_case, (holds(event_count(Q) == 500) => holds(qry:anim.evaluate(clip_with_events(Q), time(Q)) == qry:anim.evaluate(clip_without_events(Q), time(Q))))).
evidence := sampled(gen.EventEvalCase, 1000).
```

### REQ-ANI-009 — Reference fields declare deletion policies

- **Statement:** Every reference field that ANI adds to another owner's data declares one of the three policies of ADR-0205 and has a row in the reference table of DATA (`data-model/references.md`, consumed in `_interfaces.md`).
- **Priority:** must

#### AC-ANI-009.1 — Reference table is complete

- **Criterion:** Each reference field listed in [references.md](references.md) §1 has a policy, and `validate.document` reports zero references that lack a row, on a corpus of 200 generated documents.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_documents(200), reference_table("references.md section 1")].
do := [validate.document(generated_documents(200))].
expect := [every_reference_field_has_policy == true, missing_reference_rows == 0].
```

## 3. Invariants

### INV-ANI-001 — Clip identity and bounds

- **Statement:** Every clip has a unique `Id<Clip>` in its document; `1 <= duration <= MAX_CLIP_DURATION_US`; `0 <= additive_ref <= duration`; every key and event time lies in `[0, duration]`.
- **Verification:** property

```formal
statement := all(C, clip, (holds(clip_id_unique_in_document(C))
        & holds(1 =< duration(C) and duration(C) =< limit.max_clip_duration_us)
        & holds(0 =< additive_ref(C) and additive_ref(C) =< duration(C))
        & all(K, keyframe, (holds(array.any(clip_keys(C), Same(K))) => holds(0 =< time(K) and time(K) =< duration(C))))
        & all(V, anim_event, (holds(array.any(clip_events(C), Same(V))) => holds(0 =< time(V) and time(V) =< duration(C)))))).
evidence := universal.
```

### INV-ANI-002 — Channel targets are unique and enabled targets are resolvable

- **Statement:** For each clip, the targets of its channels are pairwise distinct among enabled channels, and every target names an object of the same document or of the binding's asset (REQ-ANI-005, REQ-ANI-007).
- **Verification:** property

```formal
statement := all(C, clip, holds(enabled_targets_pairwise_distinct(C))
        & all(H, channel, (holds(array.any(clip_channels(C), Same(H)))
        => holds(target_in_document(C, H) or target_in_binding_asset(C, H))))).
evidence := universal.
```

### INV-ANI-003 — Keys are strictly ordered

- **Statement:** In every `ChannelDriver::Keys` vector, `keys[i].time < keys[i+1].time` for all `i`, and every key time is in `[0, duration]`.
- **Verification:** property

```formal
statement := all(H, channel, holds(array.strictly_increasing(channel_key_times(H))))
        & all(C, clip, all(K, keyframe, (holds(array.any(clip_keys(C), Same(K))) => holds(0 =< time(K) and time(K) =< duration(C))))).
evidence := [universal, universal].
```

### INV-ANI-004 — Keys match their target kind

- **Statement:** Every `Keyframe::value` has the `ValueKind` that its channel's target declares (REQ-ANI-004).
- **Verification:** property

```formal
statement := all(H, channel, all(K, keyframe, (holds(array.any(channel_keys(H), Same(K))) => holds(channel_value_kind(K) == target_value_kind(H))))).
evidence := universal.
```

### INV-ANI-005 — Value kind of a key is canonical

- **Statement:** `ChannelValue::kind` and the target's kind rule agree for every key stored in the document; a key whose value kind differs from the target is never stored.
- **Verification:** exhaustive

```formal
statement := all(K, value_kind, all(W, value_kind, (holds(key_stored(K, W)) => holds(K == W)))).
evidence := exhaustive.
```

### INV-ANI-006 — Tangent modes are inert unless a Bezier segment touches the key

- **Statement:** A key's `tangents` affect evaluation only through a Bezier segment that starts or ends at that key; otherwise the mode is stored and ignored. Every stored `Free` handle pair satisfies the bounds of curves.md §2.3 for the segments it governs.
- **Verification:** property

```formal
statement := all(T, tangent_case, (holds((\+ bezier_touches_key(T))) => holds(qry:anim.evaluate(clip_with_tangents(T), time(T)) == qry:anim.evaluate(clip(T), time(T)))))
        & all(H, free_handle_pair, holds(curve.handle_bounds_hold(H))).
evidence := [universal, universal].
```

## 4. Notes on sharing and identity

- Keys and channels are addressed by id. Commands refer to a key as `(clip, channel, key)`, never by index. Index-based
  access exists only in queries that return sorted lists.
- Ids of keys, channels, events and layers are authored ids (contracts §6.2) allocated by the command that creates
  them. Keys that are duplicated by `clip.duplicate` or `clip.retarget` receive fresh ids; no id is reused (PER rule).
- Generated targets (generator-produced nodes, bones of generated skeletons) are referenced by their derived ids
  (contracts §6.3); a channel whose target is a derived id is valid only while the generator output contains it,
  and DATA's rule `err:node.generated_readonly` applies to channel edits that would create such a channel without
  an override (see [references.md](references.md) §2).
