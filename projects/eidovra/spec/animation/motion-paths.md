# Motion paths

Owner: ANI. Subsystem index: [index.md](index.md). Keys, handles and the Bezier form are [curves.md](curves.md); targets are [model.md](model.md) §1 and
[unified-timeline.md](unified-timeline.md) §4; skeleton evaluation is RIG ([../rigging/transform-fk.md](../rigging/transform-fk.md)).

- **Motion path** (`term:motion-path`): The curve a position-valued target draws in space over a time range, displayed in the viewport with its keys as points and its Bezier handles as spatial
handles. Editing a path edits the position keys that produce it. A path is derived data (`qry:anim.motion_path`); no path is stored (ADR-1302).


## 1. Which targets have a path

| Target | Space of the stored value | Path spaces offered | Editable |
|---|---|---|---|
| `NodeTransform { Translation }` | parent node space | `Local`, `World` | yes |
| `BoneTransform { Translation }` | parent bone space | `Local`, `World` (skeleton evaluated by RIG at each sample) | yes |
| `IkTarget { Position }` | skeleton space | `Local`, `World` | yes |
| `LayerTransform { Translation }` | sprite pixels (z = 0) | `Sprite` | yes |
| Any Vec3 `ComponentParameter` | parameter space | `Local` | yes |
| `BoneTransform { Rotation }` and other kinds | not a position | none; `qry:anim.motion_path` accepts the world tip of a bone (`BoneTip`) and is then read-only | no |

The `BoneTip` path of any bone is the world position of the bone's tail over the range, evaluated through the full pipeline including IK (`qry:anim.solved_pose`). It shows where a limb ends up; it has no keys of its
own and is edited through the IK target or the rotations that drive it.

## 2. Types and query

```rust
pub enum PathSpace { Local, World, Sprite }

pub enum PathSource { Channel(ChannelTarget), BoneTip { bone: BoneId } }

pub struct PathPoint { pub time: TimeUs, pub position: Vec3 }

pub struct PathKey {
    pub key: Id<Keyframe>,
    pub time: TimeUs,
    pub position: Vec3,                     // in the requested space
    pub in_handle: Option<Vec3>,            // absolute position of the incoming handle point in the requested space; None unless the segment is Bezier
    pub out_handle: Option<Vec3>,
}

pub struct MotionPath {
    pub samples: Vec<PathPoint>,            // at most MAX_PATH_SAMPLES, evenly spaced by `step`
    pub keys: Vec<PathKey>,                 // keys of the channel in range; empty for BoneTip
    pub space: PathSpace,
    pub editable: bool,
}
```

### qry:anim.motion_path — Sample the path of a target

- **Satisfies:** REQ-ANI-115
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, clip: Id<Clip>, source: PathSource, space: PathSpace, from: TimeUs, to: TimeUs, step: TimeUs }`. `step` 1 ..= `to − from`; the sample count `(to − from) / step + 1` is at most `MAX_PATH_SAMPLES` (4,096).
- **Result:** `MotionPath`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.channel_not_found` (no enabled channel for the target), `err:anim.path_invalid` (space not offered for the source, or an empty range), `err:anim.query_limit_exceeded`, `err:rig.no_skeleton`.

Samples are `qry:anim.evaluate` (or `qry:anim.solved_pose` for `World` and `BoneTip` paths) at `from + i × step`. In `World` space the position is the parent's world transform at that time applied to the local value; the transform of the parent is
the evaluated one, so the path moves when the parent moves. A path never reads session pose edits.

## 3. Editing

Every edit is a command on keys; the path shows the result at the next evaluation.

### cmd:curve.set_path_point — Move one key of a path to a position

- **Satisfies:** REQ-ANI-116
- **Payload:** `CurveCommand::SetPathPoint` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, position: Vec3, space: PathSpace, snap_pixel: bool }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.channel_not_found`, `err:key.not_found`, `err:key.driver_not_keys`, `err:anim.path_invalid`, `err:key.value_invalid`.
- **Undo:** One step restores the key's value (and handles, see below).
- **Surfaces:** MCP `curve_set_path_point`; CLI `eidovra curve path-point`; UI `ui:panel.viewport` (drag of a path key point), `ui:panel.anim_motion_paths` (numeric fields).

For `World` space the command converts `position` to the channel's local value with the inverse of the parent's evaluated world transform at the key's time (rigid, so always invertible), then stores it as `key.set_value`
would. With `snap_pixel` the **world or sprite** position is rounded half-even per axis to whole pixels (`pixels_per_metre` of the active projection for `World`; 1 for `Sprite`) before the conversion. The key's `Free` handles keep their offsets
relative to the key, so the whole local tangent moves with the point; `Auto` handles are recomputed. A write that would put a handle outside its segment is impossible, because the key's time does not change.

### cmd:curve.set_path_handle — Move a spatial handle of a path key

- **Satisfies:** REQ-ANI-116
- **Payload:** `CurveCommand::SetPathHandle` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, clip: Id<Clip>, channel: Id<Channel>, key: Id<Keyframe>, side: HandleSide, position: Vec3, space: PathSpace }`, with `HandleSide { In, Out }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.channel_not_found`, `err:key.not_found`, `err:key.driver_not_keys`, `err:anim.path_invalid`, `err:curve.handle_out_of_range`, `err:key.last_key_has_no_segment` (an Out handle of the last key, or an In handle of the first), `err:curve.segment_not_bezier`.
- **Undo:** One step restores the key's tangent mode and handle.
- **Surfaces:** MCP `curve_set_path_handle`; CLI `eidovra curve path-handle`; UI `ui:panel.viewport` (drag of a path handle).

The key's `TangentMode` becomes `Free`. The handle's time offset `dt` is kept (its current value, or one third of the segment for a handle that was derived), and only `dv` takes the converted offset `position_local − key.value`. So a spatial handle drag changes the spatial shape of the
segment and not its timing; timing is changed by `cmd:key.move` or by the value graph. The segment must be `Bezier` (`cmd:key.set_curve` makes it so).

### 3.1 Dragging a key in time

Dragging the time of a key along a path is `cmd:key.move` (clip-commands.md). The viewport shows the time marks (one tick per sprite frame start in the range) on the path so the artist sees the spacing; ease of in and out is spacing of ticks.

## 4. Requirements

### REQ-ANI-115 — Motion paths are derived samples of the evaluated target

- **Statement:** `qry:anim.motion_path` returns evenly spaced samples of the evaluated target (through RIG and the IK post-process for world and tip paths), the keys of the channel in range with their handle points, and stores nothing.
- **Priority:** must

#### AC-ANI-115.1 — Samples equal evaluation

- **Criterion:** For 500 generated clips with Vec3 translation channels and steps of 1 µs to 1 s, every `Local` sample equals `qry:anim.evaluate` of the target at the same time with zero differences, and the sample count equals `(to − from) / step + 1`; a request for 4,097 samples is refused with `err:anim.query_limit_exceeded`.
- **Verification:** property
- **Class:** exact

#### AC-ANI-115.2 — World path follows the parent

- **Criterion:** For a bone whose parent rotates 90 degrees about the vertical axis between 0 and 1 s while the bone's local translation is constant, the `World` path moves along a quarter circle of the local offset's length (every sample at that distance from the parent's origin within 1.0e-9 m) and the `Local` path is a single point.
- **Verification:** numerical
- **Class:** approximate

### REQ-ANI-116 — Path edits are key edits with the conversion defined

- **Statement:** `cmd:curve.set_path_point` and `cmd:curve.set_path_handle` write only the key's value, tangent mode and handle offset, converting from the requested space through the evaluated parent transform; with `snap_pixel` the position is rounded in pixel units before conversion.
- **Priority:** must

#### AC-ANI-116.1 — Round trip through World space

- **Criterion:** For 1,000 generated bone translation keys, reading a key's `World` position from `qry:anim.motion_path` and writing it back with `cmd:curve.set_path_point` in `World` space leaves the key's value within 1.0e-9 of the original in every component.
- **Verification:** property
- **Class:** approximate

#### AC-ANI-116.2 — Handle drag keeps timing

- **Criterion:** After `cmd:curve.set_path_handle` the handle's `dt` equals its value before the command (or one third of the segment, rounded half-even, when it was derived), the tangent mode is `Free`, and the path's samples at the two keys are unchanged.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-116.3 — Pixel snap

- **Criterion:** With `snap_pixel` true and `pixels_per_metre` 16, a requested world position `(0.53, 0.20, 0)` is stored as the local value of the world position `(0.5625, 0.1875, 0)` (the nearest multiples of 1/16 m, half-even on ties), and a `Sprite`-space position `(3.5, 2.5)` rounds to `(4, 2)`.
- **Verification:** unit
- **Class:** exact

### TEST-ANI-115 — Motion path query
- **Verifies:** AC-ANI-115.1, AC-ANI-115.2
- **Method:** property

### TEST-ANI-116 — Path edits
- **Verifies:** AC-ANI-116.1, AC-ANI-116.2, AC-ANI-116.3
- **Method:** property

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:anim.path_invalid` | The path space is not offered for the source, or the range is empty. | `space`, `reason` | REQ-ANI-115 |
| `err:curve.segment_not_bezier` | The segment after the key is not Bezier, so it has no handle to move. | `key` | REQ-ANI-116 |
