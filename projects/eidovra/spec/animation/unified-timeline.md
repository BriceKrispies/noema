# Unified timeline: frame-by-frame cels, skeletal, interpolated and procedural animation on one time axis

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §3 (document composition), §8 (time), §10 (numerics).
Time units are [time.md](time.md) §1. Clip, channel and target types are [model.md](model.md) §1. Layer blending is [blending.md](blending.md).
Pixel baking and its corrections are [pixel-bake.md](pixel-bake.md). PXL owns frames, cels, layers and tags; RIG owns skeletons; EDIT owns pixel
overrides; REN owns render bindings; raster owns layer transforms and effects (referenced here by id only).

ANI already represents every animation kind as channels of one clip ([model.md](model.md) REQ-ANI-001), and an PXL sprite already shows a frame
sequence with durations. This file fixes how the two meet, so that an artist mixes hand-drawn cels and skeletal, keyframed or procedural
animation in one document and one timeline, with one answer to the question "where do the pixels of this layer at this frame come from".

## 1. Terms

- **Timeline** (`term:anim-timeline`): The view of one sprite and the clips that animate it on a single axis in microseconds: the sprite's frame grid, the channels of the active clip, its clip instances, markers and audio placements. It is a read model (`qry:anim.timeline`), not a stored object; every row of it is a stored value of PXL or ANI.
- **Frame source** (`term:frame-source`): The origin of the pixels of one (layer, frame) crossing: an authored cel, a render binding's derived cel, a derived cel with manual corrections, a detached frame, or nothing.
- **Clip instance** (`term:clip-instance`): A placement of one clip inside another clip, with its own start, length, speed, offset and loop mode, so a clip can be reused and can loop independently of its parent.
- **Hold** (`term:anim-hold`): A frame whose pixels equal the previous frame's, expressed in PXL as a linked cel, in ANI as a `SpriteFrame` key that repeats a frame id.

## 2. Frame clock

The frame clock of a sprite is the pure function `frame_start_us(sprite, f) = 1000 × Σ_{j<f} duration_ms[j]` (time.md §1 rule 4). Its inverse
`frame_at_us(sprite, t)` is the largest `f` with `frame_start_us(sprite, f) <= t`, and the last frame for `t` at or after the sprite's end. Both are
exact integers. A timeline never stores a frame number as time: a placement is always a `TimeUs`, and a frame index is derived through the clock, so
retiming a frame (`cmd:frame.set_duration`) moves later frames on the axis without editing any ANI value.

## 3. Frame sources

A layer of a sprite is **authored** or **derived** (the derived flag of PXL, REQ-PXL-213). The source of the crossing (layer `L`, frame `f`) is:

| # | Condition | Source |
|---|---|---|
| 1 | `L` is authored and has a cel at `f` | `Authored { cel }` (a linked cel reports its origin cel) |
| 2 | `L` is authored and has no cel at `f` | `Empty` |
| 3 | `L` is derived, bound by render binding `b`, `f` is in `b.frame_range` and in `b.detached_frames` | `Detached { binding }` |
| 4 | `L` is derived, bound by `b`, `f` in `b.frame_range`, and at least one Active pixel entry of `b` anchors frame `f` | `DerivedCorrected { binding, entries }` |
| 5 | `L` is derived, bound by `b`, and `f` is in `b.frame_range` | `Derived { binding }` |
| 6 | `L` is derived and `f` is outside every binding range | `Empty` |

The table is total and ordered; the first matching row decides. Authored and derived layers of one sprite are composited by PXL in layer order,
so a hand-drawn layer above a derived layer is the unconditional way to add pixels that no source change can touch (pixel-bake.md §5).
`qry:anim.frame_sources` returns this table for a range of crossings.

## 4. Channel targets added to the closed set

ADR-1300 adds four channel targets and ADR-1511 two more (`LightingParameter`, `SceneObject`; the generator parameter of the gen slice is the existing `GeneratorParameter`, so it is not a new variant), because brief §1 requires keyframeable layer position, rotation, scale and effect parameters of sprite layers, and the closed set of model.md had only
visibility and opacity for sprite layers, and bone constraints and outfits (RIG) must be animatable.

```rust
// Adds six variants (four of ADR-1300, two of ADR-1511); the eight of model.md §1 (including `SpriteLayerProperty`) are unchanged.
pub enum ChannelTarget {
    // ... the eight variants of model.md §1 ...
    LayerTransform { sprite: Id<Sprite>, layer: Id<Layer>, part: LayerTransformPart },   // raster non-destructive layer transform
    EffectParameter { sprite: Id<Sprite>, path: FxParamPath },                           // EDIT `FxParamPath` (editor/non-destructive/fx-model.md): modifier, mask density, smart frame, shape and text parameters; the layer and modifier ids are inside the path. `FxParamTarget::Transform` is addressed by `LayerTransform`, not here (`err:clip.target_invalid`)
    SlotAttachment { slot: Id<Slot> },                                                   // RIG outfits.md: the active attachment of a slot
    ConstraintInfluence { constraint: Id<BoneConstraint> },                              // RIG constraints.md: the influence of a bone constraint, Scalar 0.0 ..= 1.0
    LightingParameter { preset: Id<LightingPreset>, path: ChannelParamName },            // REN material-lighting.md §4: a numeric field of a preset light or the ambient term (ADR-1511)
    SceneObject { scene: Id<Scene>, object: Id<SceneObject>, path: ChannelParamName },   // ENV scene-playback.md: scene object transform, visibility, tint and camera parameters (ADR-1511)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum LayerTransformPart { Translation, Rotation, Scale }   // Vec3 (z = 0), Scalar (radians), Vec3 (z = 1)
```

`Id<LayerEffect>` and the non-destructive layer transform are defined by the raster owner (brief §2); ANI refers to them by id and by the part list above and
requests the owner's descriptors (WG-6849 requests file). Value kinds: `Translation` and `Scale` are `Vec3`; `Rotation` is `Scalar` radians;
`EffectParameter` takes the kind of the effect's parameter descriptor (`Scalar`, `Vec3`, `Color`, `Bool`, `Int`); `SlotAttachment` is `Int` with step curves only, the value being an
attachment ordinal (outfits.md §2); `ConstraintInfluence` is `Scalar` in `[0, 1]` (the stored influence is `round_half_even(value × 1000)` permille, a value outside the range is refused with `err:key.value_invalid`). The driver shape table of model.md applies unchanged. A target whose layer, effect, slot or constraint is absent is refused with `err:clip.target_invalid`.

**Pixel snapping of evaluated values.** ANI returns `f64`. The consumer rounds at the pixel boundary: `Translation` of a pixel layer is rounded half-even to whole pixels by raster
before compositing, `Rotation` and `Scale` resample with the raster owner's transform rule (nearest-neighbour or RotSprite, chosen by the layer transform's own `resample` field), and none of them
introduces a colour that is not in the layer's palette in an indexed sprite. The snapping rule is a property of the layer transform, not of the channel, so two clips animating the same layer snap identically.

## 5. Clip instances (nested, reusable, independently looping clips)

Clips are already document objects referenced by id (model.md §1, `Clip`), so reuse is by reference. A **clip instance** places one clip inside another.

```rust
pub struct Clip {
    // ... fields of model.md §1 ...
    pub instances: Vector<ClipInstance>,    // list order = blend order, later over earlier; at most MAX_INSTANCES_PER_CLIP
}

pub struct ClipInstance {
    pub id: Id<ClipInstance>,               // prefix cin_
    pub name: ClipName,
    pub clip: Id<Clip>,                     // the placed clip; same document; never the parent or an ancestor (INV-ANI-018)
    pub start: TimeUs,                      // 0 ..= parent duration: parent time at which the instance begins
    pub length: TimeUs,                     // 1 ..= MAX_CLIP_DURATION_US: parent time span during which the instance is active
    pub offset: TimeUs,                     // 0 ..= child duration: child time at the instance's start
    pub speed_permille: u32,                // MIN_SPEED_PERMILLE ..= MAX_SPEED_PERMILLE
    pub loop_mode: LoopMode,                // independent of the child clip's own loop_mode
    pub weight_permille: u32,               // 0 ..= 1000
    pub blend: LayerBlend,                  // Override or Additive (blending.md §2)
    pub mask: Vec<MaskEntry>,               // blending.md §4 mask; empty = all targets
    pub enabled: bool,
}
```

**Evaluation.** At parent local time `t'` (time.md §2), an enabled instance is active iff `start <= t' < start + length`. Its child time is
`c = floor((t' − start) × speed_permille / 1000) + offset`, an exact integer computation (time.md §3.1), mapped by `local_time(c, child.duration, instance.loop_mode)`. The child clip is sampled
at that time into an `AnimOutput` by the same pipeline as any clip (blending.md §1) and combined into the parent's output after the parent's own channels, in list order, with the
instance's `blend`, `weight_permille / 1000` and `mask` by the rules of blending.md §2 to §4. An inactive instance contributes nothing. A `Once` instance holds the child's last value
for the rest of its `length`; `Loop` wraps; `PingPong` reflects (time.md §2). Events of a child fire when the child's local time crosses them in forward playback and are reported with the instance id.

**Depth and cycles.** The instance graph over clips is acyclic (INV-ANI-018) and its depth, counting the root clip, is at most `MAX_INSTANCE_DEPTH`. `cmd:clip.instance_add` and `cmd:clip.instance_set`
refuse a placement that would make a cycle or exceed the depth, and decoding a document refuses the same.

**Reuse and change propagation.** An instance holds the clip by id, so an edit of the child clip changes every parent that places it, at the next evaluation; no copy exists. `cmd:clip.duplicate`
(clip-commands.md) copies a clip with fresh ids and keeps its instances' references to the same child clips. `cmd:clip.instance_make_unique` replaces an instance's `clip` with a duplicate of it, the explicit way to
detach one use from the shared definition. Deleting a clip that an instance references is refused with its referrers (references.md §1 rule A10; `qry:clip.referrers` lists the instances).

### 5.1 Limits

| Name | Value | Unit | Enforced by | Error |
|---|---|---|---|---|
| `MAX_INSTANCES_PER_CLIP` | 256 | instances | `clip.instance_add` | `err:clip.limit_exceeded` |
| `MAX_INSTANCE_DEPTH` | 8 | levels | `clip.instance_add`, `clip.instance_set` | `err:clip.instance_cycle` |

### 5.2 Commands

### cmd:clip.instance_add — Place a clip inside a clip

- **Satisfies:** REQ-ANI-101
- **Payload:** `ClipCommand::InstanceAdd` — `{ project: Id<Project>, document: Id<Document>, parent: Id<Clip>, instance: ClipInstanceValue, index: Option<u32> }`, with `ClipInstanceValue` the fields of `ClipInstance` without `id`.
- **Result:** `Id<ClipInstance>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.instance_cycle` (the child is the parent, the child reaches the parent through instances, or the depth bound is exceeded), `err:clip.instance_invalid` (a field out of range, `reason` names it), `err:clip.limit_exceeded`, `err:anim.invalid_mask`.
- **Undo:** One step removes the instance.
- **Surfaces:** MCP `clip_instance_add`; CLI `eidovra clip instance add`; UI `ui:control.timeline.dopesheet_view` (drag a clip from the asset browser onto an instance lane; context menu "Place clip here").

Gates, in order: project and document open; `parent` and `instance.clip` exist in the document; every range of §5 holds; the instance graph with the new edge is acyclic and within depth; count below the limit; the mask is valid (blending.md §4).

### cmd:clip.instance_set — Replace the fields of an instance

- **Satisfies:** REQ-ANI-101
- **Payload:** `ClipCommand::InstanceSet` — `{ project: Id<Project>, document: Id<Document>, parent: Id<Clip>, instance: Id<ClipInstance>, value: ClipInstanceValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.instance_not_found`, `err:clip.instance_cycle`, `err:clip.instance_invalid`, `err:anim.invalid_mask`.
- **Undo:** One step restores the previous value.
- **Surfaces:** MCP `clip_instance_set`; CLI `eidovra clip instance set`; UI `ui:control.timeline.dopesheet_view` (drag of an instance edge or body, the instance fields of the properties panel).

A drag of the start, the length or the offset sends one command on release (the same one-envelope rule as `cmd:key.move`).

### cmd:clip.instance_remove — Remove an instance

- **Satisfies:** REQ-ANI-101
- **Payload:** `ClipCommand::InstanceRemove` — `{ project: Id<Project>, document: Id<Document>, parent: Id<Clip>, instance: Id<ClipInstance> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.instance_not_found`.
- **Undo:** One step restores the instance at its index.
- **Surfaces:** MCP `clip_instance_remove`; CLI `eidovra clip instance remove`; UI `ui:control.timeline.dopesheet_view` (Delete on a selected instance).

### cmd:clip.instance_reorder — Move an instance in blend order

- **Satisfies:** REQ-ANI-101
- **Payload:** `ClipCommand::InstanceReorder` — `{ project: Id<Project>, document: Id<Document>, parent: Id<Clip>, instance: Id<ClipInstance>, to_index: u32 }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.instance_not_found`, `err:clip.instance_invalid` (`reason = "index"` when `to_index` is not below the count).
- **Undo:** One step restores the order.
- **Surfaces:** MCP `clip_instance_reorder`; CLI `eidovra clip instance reorder`; UI `ui:control.timeline.dopesheet_view` (drag of an instance lane header).

### cmd:clip.instance_make_unique — Give an instance its own copy of its clip

- **Satisfies:** REQ-ANI-101
- **Payload:** `ClipCommand::InstanceMakeUnique` — `{ project: Id<Project>, document: Id<Document>, parent: Id<Clip>, instance: Id<ClipInstance>, name: ClipName }`.
- **Result:** `Id<Clip>` (the new clip).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.instance_not_found`, `err:clip.invalid_name`, `err:clip.limit_exceeded`.
- **Undo:** One step removes the new clip and restores the reference.
- **Surfaces:** MCP `clip_instance_make_unique`; CLI `eidovra clip instance make-unique`; UI `ui:control.timeline.dopesheet_view` (context menu "Make unique").

## 6. Queries

### qry:anim.frame_sources — Source of each (layer, frame) crossing

- **Satisfies:** REQ-ANI-100
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, layers: Option<Vec<Id<Layer>>>, frames: Option<FrameRange> }`.
- **Result:** `Vec<FrameSourceRow>`, ordered by layer index then frame, with `FrameSourceRow { layer: Id<Layer>, frame: u32, source: FrameSource }` and `FrameSource` the six outcomes of §3. At most `MAX_FRAME_SOURCE_ROWS` (262,144) rows.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:anim.query_limit_exceeded`.

### qry:anim.timeline — The unified timeline of a sprite and a clip

- **Satisfies:** REQ-ANI-100, REQ-ANI-101, REQ-ANI-120, REQ-ANI-122
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, clip: Option<Id<Clip>>, from: TimeUs, to: TimeUs }`.
- **Result:** `TimelineView { frames: Vec<FrameSpan { frame: u32, start: TimeUs, end: TimeUs }>, cel_tracks: Vec<CelTrackRow>, channel_tracks: Vec<ChannelTrackRow>, instance_lanes: Vec<InstanceLane>, marker_lane: Vec<Marker>, event_lane: Vec<AnimEvent>, audio_lanes: Vec<AudioLane> }` with every row restricted to `[from, to]`. A cel track row lists, per layer, the cel spans (frame, source of §3). A channel track row carries the channel id, target, enabled flag and key times and curves in range.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:clip.not_found`, `err:anim.query_limit_exceeded`.

The view is a pure function of stored values. Rows are ordered: cel tracks in layer order, channel tracks by channel id, instance lanes in list order, audio lanes by placement order.

## 7. Requirements

### REQ-ANI-100 — One answer for the source of every pixel crossing

- **Statement:** For every (layer, frame) crossing of a sprite, `qry:anim.frame_sources` returns exactly one `FrameSource` chosen by the ordered table of §3, and authored cels and derived cels of one sprite coexist in one timeline without either replacing the other's stored data.
- **Priority:** must

#### AC-ANI-100.1 — Table is total and ordered

- **Criterion:** For 1,000 generated sprites with 1 to 64 layers (authored layers, and at most one derived layer as REQ-PXL-262 requires), 1 to 256 frames, render bindings with random frame ranges, random detached frames and random Active pixel entries, every crossing receives exactly one source, and the source equals the first matching row of §3.
- **Verification:** property
- **Class:** exact

#### AC-ANI-100.2 — Mixed sprite example

- **Criterion:** A sprite of 8 frames has an authored layer "ink" with cels at frames 0 to 7 and a derived layer "body" bound by a binding with `frame_range` 0..=7 whose frame 5 is detached and whose frame 3 has one Active pixel entry. The query returns `Authored` for all eight "ink" crossings, `Derived` for "body" frames 0, 1, 2, 4, 6, 7, `DerivedCorrected` for frame 3 and `Detached` for frame 5, and editing a cel of "ink" changes no row of "body".
- **Verification:** unit
- **Class:** exact

### REQ-ANI-101 — Clip instances nest, loop independently and stay acyclic

- **Statement:** A clip may place other clips as instances with their own start, length, offset, speed, loop mode, weight, blend and mask; evaluation follows §5, the instance graph is acyclic and at most `MAX_INSTANCE_DEPTH` deep, and an edit of a placed clip reaches every parent that places it.
- **Priority:** must

#### AC-ANI-101.1 — Independent loops

- **Criterion:** A parent clip of duration 4 s places a child of duration 1 s with `Loop`, `start` 0, `length` 4 s, `speed_permille` 1000 and `offset` 0; the child's value at parent times 0.5 s, 1.5 s, 2.5 s and 3.5 s is equal (the child sampled at 0.5 s), and with `Once` the value at 1.5 s equals the child's last value.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-101.2 — Cycles and depth are refused

- **Criterion:** Placing a clip inside itself, placing A in B when B already places A (directly or through up to 7 levels), and placing a ninth level are each refused with `err:clip.instance_cycle` and leave the document unchanged; 1,000 generated placements into a random acyclic instance graph never produce a cycle.
- **Verification:** property
- **Class:** exact

#### AC-ANI-101.3 — Shared edit propagates

- **Criterion:** After changing one key of a child clip placed by three parents, `qry:anim.evaluate` of each parent at a time inside the instance returns the new value, and `cmd:clip.instance_make_unique` on one parent followed by the same key edit changes only the other two.
- **Verification:** unit
- **Class:** exact

### REQ-ANI-102 — Layer transform, effect parameter and attachment channels

- **Statement:** The channel targets of §4 are keyable with the driver shapes of model.md, evaluate to `f64` (or the integer kind of their descriptor), and the pixel rounding of §4 belongs to the consumer, so two clips animating one layer round identically.
- **Priority:** must

#### AC-ANI-102.1 — Round trip of the new targets

- **Criterion:** One `Channel` with a `Keys` driver for each of the 4 new target variants (and each of the 3 `LayerTransformPart` values) round-trips through canonical encoding and JSON with zero differences.
- **Verification:** round-trip
- **Class:** exact

#### AC-ANI-102.2 — Absent target refused

- **Criterion:** `cmd:clip.add_channel` with a `LayerTransform`, `EffectParameter` or `SlotAttachment` target naming a layer, effect, slot or constraint that does not exist is refused with `err:clip.target_invalid`, and the clip is unchanged.
- **Verification:** unit
- **Class:** exact

### INV-ANI-018 — The clip instance graph is acyclic and bounded

- **Statement:** For every document, the directed graph with an edge from a clip to each clip it places has no cycle, and every path has at most `MAX_INSTANCE_DEPTH` clips.
- **Verification:** property

### TEST-ANI-100 — Frame sources
- **Verifies:** AC-ANI-100.1, AC-ANI-100.2
- **Method:** property

### TEST-ANI-101 — Instances
- **Verifies:** AC-ANI-101.1, AC-ANI-101.2, AC-ANI-101.3, INV-ANI-018
- **Method:** property

### TEST-ANI-102 — New targets
- **Verifies:** AC-ANI-102.1, AC-ANI-102.2
- **Method:** round-trip

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:clip.instance_cycle` | The placement would make a cycle in the clip instance graph, or exceed `MAX_INSTANCE_DEPTH`. | `clip`, `child`, `depth` | REQ-ANI-101 |
| `err:clip.instance_invalid` | A field of a clip instance is out of range. | `field`, `reason` | REQ-ANI-101 |
| `err:clip.instance_not_found` | No clip instance with that id in the clip. | `instance` | REQ-ANI-101 |
| `err:anim.query_limit_exceeded` | A query would return more rows or samples than its bound. | `limit`, `actual` | REQ-ANI-100 |

## Terms (WG-6849)

- **Dope sheet** (`term:dope-sheet`): The view of the timeline that shows one clip's channels, keys, cel tracks, clip instances, markers and audio lanes on one time grid (`ui:control.timeline.dopesheet_view`).
- **Graph editor** (`term:graph-editor`): The view of the animation curves of the selected channels as value over time with Bezier handles (`ui:panel.animation_curves`).
