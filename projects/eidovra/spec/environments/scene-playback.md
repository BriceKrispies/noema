# Scene cameras, scene timeline, playback and scene rendering

Owner: ENV. Decisions: ADR-1459 (the scene timeline binds ANI clips to scene properties; there is no second animation model), ADR-1460 (a scene frame is a pure function of the scene and a time).
Requirements: REQ-ENV-170 to REQ-ENV-174. Scene-level lighting is `SceneObjectKind::Light` and the art direction's key light (`depth-render.md`, `rendering/`); scene-level particle systems are generated objects
(`ObjectContent::Generated` whose plan is a GRM particle emitter, `model-scene.md` §1); this file adds what animates and renders them together.

## 1. Cameras

`SceneObjectKind` gains a variant (index 4, appended, after those of `composition.md` §3.1):

```rust
/// A scene camera. Its placement is the object's transform (yaw-only); the rest is the view.
Camera(SceneCamera)

pub struct SceneCamera {
    /// Width and height of the view in canonical output pixels, 16..=4096 each.
    pub view_px: Vec2u,
    /// Orthographic half-height of the view in metres, finite, in [0.5, 4096.0]. The visible width is `view_px.x / view_px.y * 2 * half_height_m`.
    pub half_height_m: f64,
    /// The REN projection of the view (`rendering/projection.md`); the key light and atmosphere are the scene's.
    pub projection: ProjectionRef,
    /// Look-at offset in metres from the transform's translation, in the ground plane.
    pub focus_offset: Vec2,
    /// Whole-pixel snapping of the camera translation in output pixels (so scrolling never produces sub-pixel shimmer): `true` rounds the camera position to the output pixel grid.
    pub pixel_snap: bool,
}
```

At most one camera is **active** per scene (`Scene::active_camera: Option<Id<SceneObject>>`, which must name a camera object); the active camera is the view of playback, of `RenderSource::Scene` renders and of scene sequence exports. A scene with no active camera
renders with the binding's own camera (`rendering/camera.md`), as before. Parallax offsets are the `camera_delta_px` of the active camera against its reference position (`depth-render.md` §3) with `pixel_snap` applied first, so a parallax layer's offset is always whole pixels (ADR-0706).

### cmd:scene.camera_set — Set the active camera

- **Satisfies:** REQ-ENV-170
- **Payload:** `{ project, document, scene, camera: Option<Id<SceneObject>> }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`
- **Undo:** One step restores the previous active camera.
- **Surfaces:** MCP tool `scene_camera_set`; CLI `eidovra scene camera-set`; UI: `ui:control.timeline.scene_view` camera selector, the camera entry of the scene hierarchy context menu "Set as active camera".

A camera object is created, edited and deleted by `scene.object_add`, `scene.object_update` and `scene.object_delete` with `SceneObjectKind::Camera`, whose validation is `err:scene.camera_invalid` (view size, half height, pixel snap with a non-finite value, a projection reference that does not resolve).
Deleting the active camera clears `active_camera` in the same undo step.

## 2. The scene timeline

### type:SceneTimeline

- **Owner:** ENV

```rust
/// Stored in `Scene::timeline`. Time is `TimeUs`; the duration is at most 3 600 000 000 us (1 hour).
pub struct SceneTimeline {
    pub duration_us: i64,                  // > 0
    pub loop_mode: SceneLoop,
    pub fps: u16,                          // the render and preview rate, 1..=240; default 12
    pub tracks: Vec<SceneTrack>,           // at most MAX_SCENE_TRACKS = 256, in evaluation order (later tracks win equal targets)
    pub markers: Vec<SceneMarker>,         // at most 256, ascending time
}

pub enum SceneLoop { Once, Loop, PingPong }

pub struct SceneTrack {
    pub id: u16,                           // unique in the timeline, stable
    pub target: TrackTarget,
    pub clip: Id<Clip>,                    // ANI clip of any document of the project (reference row R50)
    pub offset_us: i64,                    // timeline time at which the clip's time 0 plays
    pub speed: f64,                        // finite, in [0.01, 100.0]
    pub looping: bool,                     // repeat the clip to fill the track's span
    pub span_us: Option<i64>,              // None: until the end of the timeline
    pub enabled: bool,
}

pub enum TrackTarget {
    /// The clip's `SceneObject` channels drive this object's properties (ANI `ChannelTarget::SceneObject`, ANI request CR-ENV-5).
    Object(Id<SceneObject>),
    /// A group's descendants by object id are driven by the clip's channels, which name them directly: the target is the scene itself.
    Scene,
    /// The active camera, whichever object it is at evaluation time.
    ActiveCamera,
}

pub struct SceneMarker { pub time_us: i64, pub name: EnvName }
```

An object may also have an animation of its asset (its own clip, `ObjectContent::Asset::clip`, `time`); the scene timeline drives **scene-level** properties (transform, visibility, light parameters, camera values), and the asset clip drives the asset's own nodes. Both advance with the scene time:
the asset's local time is `time + scene_time`, modulo the asset clip's duration by its own loop mode. Independently looping scene objects therefore need nothing more than an asset clip with its own loop mode (ANI nested and independently looping animations); a scene track with `looping` repeats a scene-level clip.

### 2.1 Evaluation

`scene_pose(scene, t) -> ScenePose` is a pure function of the stored scene (with composition resolved, `composition.md` §6) and a time `t` in microseconds:

1. `t' = loop_time(t, duration_us, loop_mode)`: `Once` clamps to `[0, duration_us]`; `Loop` is `t mod duration_us` (non-negative); `PingPong` reflects.
2. For each enabled track in list order: `local = (t' - offset_us) * speed`; if `local < 0`, or past `span_us` for a non-looping track, the track contributes nothing; otherwise the clip is sampled (`animation/` sampling, `ChannelValue`s) at `local` (looping tracks take `local mod clip duration`).
3. The sampled channels are applied to the resolved values of their targets, overriding them for that evaluation: **animation wins over the static value and over the instance overlay** (`composition.md` §6 step 4 and step 6). A later track's value for the same property wins.
4. The pose carries the world transform, visibility and light and camera values of every object at `t`, plus the asset time of every placement.

The pose is derived, never stored. Evaluation order is the order of the document and does not depend on wall-clock time, the machine or the number of threads (INV-ENV-034).

### type:ScenePoseCommand — Payload enum added to `SceneCommand`

- **Owner:** ENV

```rust
pub enum SceneTimelineCommand {
    TimelineSet   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, duration_us: i64, loop_mode: SceneLoop, fps: u16 },
    TrackAdd      { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, target: TrackTarget, clip: Id<Clip>, offset_us: i64, speed: f64, looping: bool, span_us: Option<i64> },
    TrackUpdate   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, track: u16, value: SceneTrackValue },
    TrackRemove   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, track: u16 },
    TrackMove     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, track: u16, index: u32 },
    MarkerSet     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, markers: Vec<SceneMarker> },
    CameraSet     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, camera: Option<Id<SceneObject>> },
}

/// The writable fields of a `SceneTrack` (everything except `id`).
pub struct SceneTrackValue { pub target: TrackTarget, pub clip: Id<Clip>, pub offset_us: i64, pub speed: f64, pub looping: bool, pub span_us: Option<i64>, pub enabled: bool }
```

### cmd:scene.timeline_set — Set duration, loop mode and rate

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, duration_us, loop_mode, fps }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.timeline_invalid`
- **Undo:** One step restores the previous values.
- **Surfaces:** MCP tool `scene_timeline_set`; CLI `eidovra scene timeline-set`; UI: `ui:control.timeline.scene_view` header fields.

### cmd:scene.track_add — Add a track

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, target, clip, offset_us, speed, looping, span_us }`
- **Result:** `u16`, the new track id (the smallest unused id).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.timeline_invalid`, `err:scene.track_clip_missing`, `err:scene.limit_exceeded`
- **Undo:** One step removes the track.
- **Surfaces:** MCP tool `scene_track_add`; CLI `eidovra scene track-add`; UI: `ui:control.timeline.scene_view` "+ track", drop of a clip onto an object row.

### cmd:scene.track_update — Replace a track's value

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, track, value: SceneTrackValue }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.track_not_found`, `err:scene.timeline_invalid`, `err:scene.track_clip_missing`
- **Undo:** One step restores the previous value.
- **Surfaces:** MCP tool `scene_track_update`; CLI `eidovra scene track-update`; UI: `ui:control.timeline.scene_view` track properties and clip drag.

### cmd:scene.track_remove — Remove a track

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, track }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.track_not_found`
- **Undo:** One step restores the track at its index.
- **Surfaces:** MCP tool `scene_track_remove`; CLI `eidovra scene track-remove`; UI: `ui:control.timeline.scene_view` track context menu Delete.

### cmd:scene.track_move — Reorder a track

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, track, index }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.track_not_found`, `err:scene.object_index_invalid`
- **Undo:** One step restores the order.
- **Surfaces:** MCP tool `scene_track_move`; CLI `eidovra scene track-move`; UI: drag of a track row in `ui:control.timeline.scene_view`.

### cmd:scene.marker_set — Replace the markers

- **Satisfies:** REQ-ENV-171
- **Payload:** `{ project, document, scene, markers: Vec<SceneMarker> }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.timeline_invalid`
- **Undo:** One step restores the markers.
- **Surfaces:** MCP tool `scene_marker_set`; CLI `eidovra scene marker-set`; UI: marker ruler of `ui:control.timeline.scene_view`.

Markers are exported as named times (`scene-export.md`) so an engine can fire events at them; they are timeline data, not ANI events.

### qry:scene.pose — Evaluate the scene at a time

- **Satisfies:** REQ-ENV-172
- **Parameters:** `{ project, document, scene, time_us: i64, objects: Option<Vec<Id<SceneObject>>> }`
- **Result:** `ScenePose { time_us: i64, loop_time_us: i64, objects: Vec<(Id<SceneObject>, PoseObject { world: Transform, visible: bool, asset_time_us: i64, light: Option<LightSpec>, camera: Option<SceneCamera> })> }` in `ObjectKey` order; `objects = None` returns every authored object (at most 4096 rows; above that the query is paged by `after`).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.limit_exceeded`

### qry:scene.timeline_get — The timeline with resolved clip names

- **Satisfies:** REQ-ENV-171
- **Parameters:** `{ project, document, scene }`
- **Result:** `{ timeline: SceneTimeline, clips: Vec<(Id<Clip>, SmolStr, i64)> }` with each clip's name and duration.
- **Errors:** `err:document.not_found`, `err:scene.not_found`

## 3. Playback

Scene playback is session state, like asset playback (`animation/time.md` §4): the playhead and the play, pause and seek commands are ANI's with a new target. ANI's `PlaybackTarget` gains `SceneTimeline { scene: Id<Scene> }` (ANI request CR-ENV-6) and `cmd:anim.play`,
`cmd:anim.pause`, `cmd:anim.stop`, `cmd:anim.seek` and `cmd:anim.set_speed` act on it; `loop_mode` and `duration_us` come from `SceneTimeline`. The viewport shows `qry:scene.pose` at the playhead; on every playhead change only the objects whose track values changed are re-posed (class M of `composition.md` §6 is not
triggered, because the pose is not a stored change). Preview rate is `fps`; the playhead time is always an integer multiple of `1_000_000 / fps` microseconds, rounded half-up, when stepping, and free when scrubbing. Scene playback never writes the document.

## 4. Rendering complete scenes

A complete scene is rendered by REN with `RenderSource::Scene { scene, time }` (`rendering/pipeline.md`) at the pose of `time`, through the active camera when set. Image, sequence and sheet output are export targets (`export/scene-export.md`): `ExportTarget::SceneImage`, `SceneSequence`
and `SceneSheet`. This file states the contract they rely on:

- **One frame** is `render(scene_pose(scene, t), camera, art_direction)` and is a pure function of the stored scene, the time and the render settings (INV-ENV-034; the canonical renderer is deterministic, ADR-0420).
- **A sequence** is the frames at `t_k = round_half_up(k * 1_000_000 / fps)` for `k = 0, 1, ...` while `t_k < duration_us` (for `Once`, `t_k <= duration_us`); at most 4096 frames (`err:export.frames_empty` for none, `err:export.resource_limit` above).
- **Seamless loops.** For `Loop` and `PingPong` scenes the last sequence frame is the one before the first, so a sequence of a looping scene shows no duplicate frame at the seam.
- **Scene-level particle systems and effects.** A particle system is a generated object (`ObjectContent::Generated`, R27) whose generator graph is a particle graph (`synthesis/procedural/catalog-simulation.md`, `physics/vfx-simulation.md`: stateless particles by closed form). Its state at a scene time is a function of the pose's `asset_time_us` for that object, so a scene frame, a sequence and a preview agree and no particle state is stored in the scene. A scene has no second effects mechanism.
- **Layers.** A scene may render as one composite or per depth band (`depth-render.md` `ExportPlan`); the per-band sets are what `RuntimePackage` scene targets carry.

## 5. Reference rows

| Row | Field | Target | Cardinality | Scope | Delete policy | Copy | Import |
|---|---|---|---|---|---|---|---|
| R50 | `SceneTrack::clip` | `Clip` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination project |
| R51 | `SceneTrack::target` (variant `Object`) | `SceneObject` | 1 | same scene | Cascade (the track is removed with its object, in the same undo step) | Remap | Remap |
| R52 | `Scene::active_camera` | `SceneObject` | 0..1 | same scene | Nullify | Remap | Remap |
| R53 | `SnapSettings::tile_grid` | `TileLayer` | 0..1 | same scene | Nullify | Remap | Remap |

## 6. Requirements

### REQ-ENV-170 — Animated cameras
- **Statement:** A scene has at most one active camera whose view, pixel snapping and parallax offset are part of the pose; a camera object validates; deleting the active camera clears the setting in the same undo step.
- **Priority:** must

#### AC-ENV-170.1 — Whole-pixel parallax
- **Criterion:** For 10000 generated camera positions with `pixel_snap = true`, every band's parallax offset is an integer number of output pixels, the camera position is a multiple of one output pixel, and the offsets equal `camera_delta_px` of the snapped position.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, camera_case, holds(env.parallax_offsets_integral(C)) & holds(env.camera_on_pixel_grid(C)) & holds(env.offsets_equal_delta_of_snapped(C))).
evidence := sampled(gen.CameraCase, 10000).
```

#### AC-ENV-170.2 — Active camera lifecycle
- **Criterion:** `cmd:scene.camera_set` with a non-camera object returns `err:scene.object_kind_mismatch`; deleting the active camera and one `history.undo` restores both the object and the setting; a half height of 0.4 returns `err:scene.camera_invalid`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_camera_and_objects].
do := [camera_set(non_camera_object), camera_set(camera), object_delete(camera), undo(), object_update_half_height(0.4)].
expect := [error_code(1) == "scene.object_kind_mismatch", active_camera_after(3) == none, active_camera_after(4) == camera, error_code(5) == "scene.camera_invalid"].
```

### REQ-ENV-171 — Scene timeline and tracks
- **Statement:** A scene timeline binds clips to scene targets with offset, speed, loop and span; tracks are validated, ordered, and removed with their object.
- **Priority:** must

#### AC-ENV-171.1 — Track validation and cascade
- **Criterion:** `cmd:scene.track_add` with a speed of 0.001 or 101 returns `err:scene.timeline_invalid`; a clip that does not resolve returns `err:scene.track_clip_missing`; deleting an object removes its tracks and one undo restores both; the 257th track returns `err:scene.limit_exceeded`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_object("door"), clip("door_open"), tracks_present(256)].
do := [track_add_speed(0.001), track_add_speed(101.0), track_add_missing_clip(), object_delete("door"), undo(), track_add_valid()].
expect := [error_code(1) == "scene.timeline_invalid", error_code(2) == "scene.timeline_invalid", error_code(3) == "scene.track_clip_missing", tracks_of_door_after(4) == 0, tracks_of_door_after(5) == 1, error_code(6) == "scene.limit_exceeded"].
```

### REQ-ENV-172 — Deterministic pose evaluation
- **Statement:** The pose at a time is a pure function of the stored scene and the time; animation wins over static values and overlays; a later track wins equal targets; looping modes are exact.
- **Priority:** must

#### AC-ENV-172.1 — Loop time
- **Criterion:** For 10000 generated times and durations, `loop_time` equals `t clamped` for `Once`, `t mod d` (non-negative) for `Loop` and the reflection of `t mod 2d` for `PingPong`, and `scene_pose` at `t` equals `scene_pose` at `t + d` for `Loop`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, loop_time_case, holds(env.loop_time(T) == env.reference_loop_time(T)) & holds(env.pose_at_t_equals_pose_at_t_plus_d_if_loop(T))).
evidence := sampled(gen.LoopTimeCase, 10000).
```

#### AC-ENV-172.2 — Precedence
- **Criterion:** With a static transform, an overlay transform and an animated transform on one object, the pose shows the animated value; with two tracks driving the same channel, the later track's value; removing the animation shows the overlay value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_object_static_overlay_and_two_tracks].
do := [pose_at(500000), remove_later_track_then_pose(), remove_all_tracks_then_pose()].
expect := [pose_value(1) == later_track_value, pose_value(2) == earlier_track_value, pose_value(3) == overlay_value].
```

#### AC-ENV-172.3 — Independence from execution
- **Criterion:** The poses of 100 generated scenes at 50 times each are byte-identical on native x86-64, aarch64 and wasm32 and for 1, 2 and 8 worker threads.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated_scenes(100), times_per_scene(50)].
reference := native_build.
expect := [bytes_equal(pose_bytes_wasm32, pose_bytes_native), bytes_equal(pose_bytes_aarch64, pose_bytes_native), bytes_equal(pose_bytes_threads_8, pose_bytes_threads_1)].
```

### REQ-ENV-173 — Scene playback is session state
- **Statement:** Playing, pausing, seeking and scrubbing a scene never writes the document or the history; stepping lands on integer frame times at the timeline rate.
- **Priority:** must

#### AC-ENV-173.1 — Playback leaves the document unchanged
- **Criterion:** After play, pause, seek to 10 times and stop on a scene, the document hash, the history length and the undo cursor are equal to before.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_timeline_and_tracks, document_hash_before, history_length_before].
do := [anim_play_scene(), anim_pause(), seek_ten_times(), anim_stop()].
expect := [document_hash_equal, history_length_equal, undo_cursor_equal].
```

### REQ-ENV-174 — Scene frames and sequences
- **Statement:** A scene frame is a pure function of the scene, the time and the render settings; a sequence of a looping scene has no duplicate seam frame; frame times are exact.
- **Priority:** must

#### AC-ENV-174.1 — Frame times and seam
- **Criterion:** For fps in 1..=240 and durations in 1..=3 600 000 000 us, the sequence times are `round_half_up(k * 1e6 / fps)` for `k` from 0 while below the duration, the count is `ceil(duration * fps / 1e6)` for `Loop` and `PingPong`, and for `Loop` the first frame equals the render at time 0 and no frame equals the render at the duration.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, sequence_case, holds(env.sequence_times(S) == env.reference_sequence_times(S)) & holds(env.sequence_count_ok(S)) & holds(env.no_frame_at_duration_for_loop(S))).
evidence := sampled(gen.SequenceCase, 10000).
```

## 7. Invariants

### INV-ENV-034 — The pose is pure
- **Statement:** `scene_pose(scene, t)` is a function of the stored project values reachable from the scene and of `t` only.
- **Verification:** property

```formal
statement := all(C, pose_case, holds(env.scene_pose(scene(C), time(C)) == env.scene_pose(env.copy_of_scene(C), time(C)))).
evidence := universal.
```

## 8. Tests

### TEST-ENV-170 — Camera suite
- **Verifies:** AC-ENV-170.1, AC-ENV-170.2
- **Method:** property test of the whole-pixel rule over generated cameras; an integration test of the camera lifecycle.

### TEST-ENV-171 — Timeline suite
- **Verifies:** AC-ENV-171.1
- **Method:** integration test of the track commands with the limit fixture.

### TEST-ENV-172 — Pose suite
- **Verifies:** AC-ENV-172.1, AC-ENV-172.2, AC-ENV-172.3, INV-ENV-034
- **Method:** property tests of loop time and purity; an integration test of precedence; the cross-platform conformance run.

### TEST-ENV-173 — Playback suite
- **Verifies:** AC-ENV-173.1
- **Method:** integration test with the document hash and history length as oracles.

### TEST-ENV-174 — Sequence suite
- **Verifies:** AC-ENV-174.1
- **Method:** property test of the frame-time rule against a reference computed in exact integer arithmetic.
