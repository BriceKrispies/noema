# Animation painting with automatic frame advancement, and drawing timelapse

Owner: ANI. Subsystem index: [index.md](index.md). Frames, cels and links are ASE ([../editor/pixel-editor/structure/frames.md](../editor/pixel-editor/structure/frames.md), [cels.md](../editor/pixel-editor/structure/cels.md)); drawing is `cmd:draw.stroke`
([../editor/pixel-editor/tools/stroke-model.md](../editor/pixel-editor/tools/stroke-model.md)); revisions and history are PER ([../persistence/commands-history-revision-branch.md](../persistence/commands-history-revision-branch.md)).
Both features here are authoring aids over commands that already exist; they add settings, plans and one recording record, never a second way to draw or to keep history (ADR-1305).

## 1. Terms

- **Paint advance** (`term:paint-advance`): The session setting under which finishing a stroke on a plain layer holds the drawing for some frames and moves the frame cursor on, creating frames at the end of the sprite when the setting says so, so the artist draws a sequence without touching the timeline.
- **Timelapse** (`term:timelapse`): A recording of the revisions of a document made while it was recording, played back as a sped-up video of one sprite frame.

## 2. Paint advance

```rust
pub struct PaintAdvance {                 // session state per document (not in history)
    pub enabled: bool,                    // default false
    pub step: i32,                        // frames the cursor moves after the stroke; -8 ..= 8, not 0; default 1
    pub hold: u32,                        // frames the drawing occupies, including the stroked frame; 1 ..= 24; default 1
    pub trigger: AdvanceTrigger,          // StrokeEnd (default) or Manual
    pub at_end: AtEnd,                    // what to do when the cursor would pass the last (or first) frame of the scope
    pub scope: AdvanceScope,              // WholeSprite (default) or ActiveTag
    pub copy_to_new: bool,                // a created frame's cel on the active layer starts as a copy of the stroked cel (trace-and-redraw); default false
}
pub enum AdvanceTrigger { StrokeEnd, Manual }
pub enum AtEnd { Stop, Wrap, Create }     // default Create
pub enum AdvanceScope { WholeSprite, ActiveTag }
```

### 2.1 The plan

The advance is a **pure plan** computed from the sprite and the setting, so the interface and an MCP client send the same commands:

```text
plan(sprite, layer, frame f, s: PaintAdvance) -> AdvancePlan { actions: Vec<AdvanceAction>, next_frame: Option<u32> }

AdvanceAction = LinkCel { layer, from: u32, to: u32 }     // cmd:cel.link
              | CopyCel { layer, from: u32, to: u32 }     // cmd:cel.move with Copy
              | CreateFrame { index: u32 }                // cmd:frame.create
```

Let `[lo, hi]` be the frame bounds of the scope (the whole sprite, or the active tag's frames; no active tag falls back to the whole sprite). The rules, in order:

1. If `layer` is not a plain, unlocked image layer (a derived layer, a locked layer or a tilemap layer), the plan is refused (`err:anim.paint_advance_invalid`, `reason = "layer"`).
2. **Held frames.** For `k` from 1 to `hold − 1`, with `g = f + k × sign(step)`: the hold stops at the first `g` outside `[lo, hi]`, except that a `g` beyond `hi` is allowed when `at_end` is `Create` and rule 4 permits creating frames; the hold also stops at the first `g` whose frame has a non-empty cel on `layer` (an existing drawing is never overwritten). The held frames are `H`.
3. **Target.** `t = f + step`. If `t` is in `[lo, hi]`: `next_frame = t`.
4. **At the end.** If `t > hi` or `t < lo`: `Stop`: `next_frame = None`; `Wrap`: `t` is wrapped modulo the scope length into `[lo, hi]` and `next_frame = t`; `Create`: when the scope reaches the sprite's last frame and the move is forward, one `CreateFrame { index }` is added for every frame from `hi + 1` up to `max(t, max(H))`, each new frame taking the duration of frame `f`, and `next_frame = t`; with `copy_to_new` the cel of the stroked layer at the first created frame is a `CopyCel` of frame `f`'s cel. `Create` with `t < lo`, or with an `ActiveTag` that ends before the sprite's last frame, behaves as `Stop` (creating a frame inside a tag would shift tags, which the user does on purpose).
5. **Order.** The actions are ordered: every `CreateFrame` (ascending), then every `CopyCel`, then every `LinkCel` (ascending by `to`).
6. With `trigger = Manual` the plan is the same but is computed and sent only by `cmd:anim.paint_advance_apply`, which the interface binds to a key; no stroke triggers it.

The sprite's total frame count after the plan stays within `MAX_FRAMES` (ASE); exceeding it is `err:anim.paint_advance_invalid` (`reason = "frame_limit"`), computed before any action is sent.

### 2.2 The envelope

With `trigger = StrokeEnd`, the interface sends one envelope per stroke: the `cmd:draw.stroke` of the gesture, then the actions of the plan in the order they are listed, so a single undo step undoes the stroke, its holds and the created frames together. Then it sends the session command
`cmd:frame.seek` to `next_frame`. A refused action refuses the whole envelope (the stroke included) and shows the error; the document is unchanged.

### cmd:anim.set_paint_advance — Set the paint advance session

- **Satisfies:** REQ-ANI-140
- **Payload:** `AnimCommand::SetPaintAdvance` — `{ document: Id<Document>, value: PaintAdvance }`.
- **Result:** `()`.
- **Errors:** err:document.not_found, err:document.not_open, `err:anim.paint_advance_invalid` (`reason`: `step`, `hold`).
- **Undo:** none: session state, never in history.
- **Surfaces:** MCP `anim_set_paint_advance`; CLI `eidovra anim paint-advance`; UI `ui:panel.anim_paint` (all fields), `ui:panel.tool_options` (Auto-advance toggle for draw tools).

### cmd:anim.paint_advance_apply — Run the advance plan now

- **Satisfies:** REQ-ANI-140
- **Payload:** `AnimCommand::PaintAdvanceApply` — `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: u32 }`.
- **Result:** `Option<u32>`, the frame the cursor moves to (`None` when the plan stopped).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:layer.not_found`, `err:anim.paint_advance_invalid`, and the errors of `cmd:cel.link`, `cmd:cel.move` and `cmd:frame.create` that the plan's actions can return.
- **Undo:** One step undoes every action of the plan together (the cursor move is session state and not undone).
- **Surfaces:** MCP `anim_paint_advance_apply`; CLI `eidovra anim paint-advance-apply`; UI `ui:panel.anim_paint` ("Advance now"), key `Alt+Right` while a draw tool is active (the manual trigger).

### qry:anim.paint_advance_plan — Compute the plan without applying it

- **Satisfies:** REQ-ANI-140
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: u32, value: Option<PaintAdvance> }` (absent: the session value).
- **Result:** `AdvancePlan`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:layer.not_found`, `err:anim.paint_advance_invalid`.

## 3. Timelapse

A timelapse is a list of revisions. The document history already stores every state (PER), so a recording stores **no pixels**: it stores which revisions to show and when each was made. A frame of the video is the canonical composite of one sprite frame as it was at one revision
(a pure function of the document value at that revision, rendered into the derived store). Because the revisions are the history itself, a timelapse is exact and its size is the size of its capture list.

```rust
pub struct Timelapse {
    pub id: Id<Timelapse>,                 // prefix tlp_
    pub name: ClipName,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: TimelapseFrame,             // Fixed(u32) or Active (the sprite frame that was active when the revision was made, recorded per capture)
    pub min_interval_ms: u32,              // 0 ..= 60,000; captures closer than this to the previous one replace it
    pub state: TimelapseState,             // Recording or Stopped
    pub captures: Vec<Capture>,            // at most MAX_TIMELAPSE_CAPTURES; ascending `at_ms`
}
pub struct Capture { pub revision: RevisionId, pub at_ms: u64, pub frame: u32 }   // at_ms: host time (Timestamp) of the revision; frame: the displayed frame
pub enum TimelapseFrame { Fixed(u32), Active }
pub enum TimelapseState { Recording, Stopped }
```

**Retention.** Every revision named by a capture is kept by compaction for as long as the timelapse exists: it is a retention root of `persistence/dependencies-cache-gc.md` §2 (root 6, derived from `Document.timelapses`, no stored pin field), so history compaction never removes it. Deleting the timelapse releases the pins (the revisions stop being roots at the next compaction). `MAX_TIMELAPSE_CAPTURES` is 100,000 per timelapse
and `MAX_TIMELAPSES_PER_PROJECT` is 16; a recording reaching the capture limit stops with `err:anim.timelapse_limit_exceeded` reported as a notification, and the captures already made stay.

**Capture rule.** While a timelapse is `Recording`, a new revision of its document is captured iff the revision's diff against its parent (`qry:revision.diff`) changes the recorded sprite, and, when `min_interval_ms > 0`, at least that long has passed since the previous capture; otherwise it replaces the previous capture
(so a burst of strokes shows its last state). Undo and redo create no revision and are not captured; the captured revisions are the creation history. The host sends `cmd:anim.timelapse_capture` for each revision-created event with its own time.

### cmd:anim.timelapse_start — Start recording

- **Satisfies:** REQ-ANI-141
- **Payload:** `AnimCommand::TimelapseStart` — `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, name: ClipName, frame: TimelapseFrame, min_interval_ms: u32, now: Timestamp }`.
- **Result:** `Id<Timelapse>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:clip.invalid_name`, `err:anim.timelapse_invalid` (`field`), `err:anim.timelapse_limit_exceeded`, `err:anim.timelapse_active` (a recording of the document is already running).
- **Undo:** One step removes the timelapse record (and releases pins). The revisions are unaffected.
- **Surfaces:** MCP `anim_timelapse_start`; CLI `eidovra anim timelapse-start`; UI `ui:panel.anim_timelapse` ("Record").

The first capture is the head revision at `now`.

### cmd:anim.timelapse_capture — Record one revision

- **Satisfies:** REQ-ANI-141
- **Payload:** `AnimCommand::TimelapseCapture` — `{ project: Id<Project>, timelapse: Id<Timelapse>, revision: RevisionId, now: Timestamp, frame: u32 }`.
- **Result:** `bool`, true when a capture was added or replaced one.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`, `err:anim.timelapse_not_recording`, `err:anim.timelapse_limit_exceeded`, `err:revision.not_found`.
- **Undo:** none: the capture is a consequence of an edit and is written by the host's revision subscriber, not a user edit; it creates no revision (a capture of a revision must never create a revision).
- **Surfaces:** MCP `anim_timelapse_capture`; CLI `eidovra anim timelapse-capture`; UI: none, sent by the host's revision subscriber (reason: a capture is a consequence of an edit, not a user action).

### cmd:anim.timelapse_stop — Stop recording

- **Satisfies:** REQ-ANI-141
- **Payload:** `AnimCommand::TimelapseStop` — `{ project: Id<Project>, timelapse: Id<Timelapse> }`.
- **Result:** `u32`, the capture count.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`, `err:anim.timelapse_not_recording`.
- **Undo:** One step sets the state back to `Recording`.
- **Surfaces:** MCP `anim_timelapse_stop`; CLI `eidovra anim timelapse-stop`; UI `ui:panel.anim_timelapse` ("Stop").

### cmd:anim.timelapse_delete — Delete a timelapse

- **Satisfies:** REQ-ANI-141
- **Payload:** `AnimCommand::TimelapseDelete` — `{ project: Id<Project>, timelapse: Id<Timelapse> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`.
- **Undo:** One step restores the record and its pins.
- **Surfaces:** MCP `anim_timelapse_delete`; CLI `eidovra anim timelapse-delete`; UI `ui:panel.anim_timelapse` (Delete).

### qry:anim.timelapse_list — List timelapses

- **Satisfies:** REQ-ANI-141
- **Parameters:** `{ project: Id<Project>, document: Option<Id<Document>> }`.
- **Result:** `Vec<TimelapseSummary { id: Id<Timelapse>, name: ClipName, document: Id<Document>, sprite: Id<Sprite>, state: TimelapseState, captures: u32, first_ms: u64, last_ms: u64 }>` ordered by id.
- **Errors:** err:project.not_found, err:validate.project_not_open.

### qry:anim.timelapse_plan — Turn captures into video frames

- **Satisfies:** REQ-ANI-142
- **Parameters:** `{ project: Id<Project>, timelapse: Id<Timelapse>, params: TimelapsePlanParams }`, with `TimelapsePlanParams { fps: u32, mode: PacingMode, idle_cap_ms: u32, end_hold_frames: u32 }` and `PacingMode { Realtime, Duration { target_ms: u64 }, EvenlySpaced }`; `fps` 1 ..= 60; `idle_cap_ms` 0 ..= 3,600,000 (0: no cap); `end_hold_frames` 0 ..= 600.
- **Result:** `TimelapsePlan { frames: Vec<PlanFrame { capture: u32, hold: u32 }>, total_frames: u64, duration_ms: u64 }`. The sum of `hold` plus `end_hold_frames` equals `total_frames`; at most `MAX_TIMELAPSE_VIDEO_FRAMES` (36,000).
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`, `err:anim.timelapse_invalid`, `err:anim.query_limit_exceeded`.

**Pacing (integer arithmetic).** Let the gaps `g_i = min(at_{i+1} − at_i, idle_cap_ms if non-zero)` for `i` in `0 .. n−2`. `Realtime`: the video shows capture `i` for `max(1, (g_i × fps + 500) / 1000)` frames (integer division, floor). `EvenlySpaced`: every capture is shown for 1 frame.
`Duration { target_ms }`: with `G = Σ g_i`, `hold_i = max(1, (g_i × target_ms × fps + G × 500) / (G × 1000))` in 64-bit integer arithmetic with floor division. The last capture is shown 1 frame plus `end_hold_frames`. A recording with one capture yields one frame plus `end_hold_frames`.
When `G` is 0 every hold is 1.

### qry:anim.timelapse_frame — Which image shows capture `i`

- **Satisfies:** REQ-ANI-142
- **Parameters:** `{ project: Id<Project>, timelapse: Id<Timelapse>, capture: u32, zoom: u32 }`, `zoom` 1 ..= 8.
- **Result:** `TimelapseImage { revision: RevisionId, sprite: Id<Sprite>, frame: u32, request: ContentHash, state: TimelapseImageState }` with `TimelapseImageState { Ready(ContentHash), Pending(JobId) }`; the pixels are the derived-store entry `Ready`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`, `err:anim.timelapse_invalid` (capture index outside the list), `err:revision.not_found` (the revision was lost; reported with the capture index, the other captures still play).

The composite is canonical (integer, contracts §13), at the sprite's size scaled by nearest-neighbour replication `zoom`, so two plays of one timelapse show identical pixels. Playback in the interface steps `PlanFrame`s with a view timer (view state: no command, no history).

### cmd:anim.timelapse_export — Export a timelapse as a GIF or a PNG sequence

- **Satisfies:** REQ-ANI-143
- **Payload:** `AnimCommand::TimelapseExport` — `{ project: Id<Project>, timelapse: Id<Timelapse>, params: TimelapsePlanParams, format: TimelapseFormat, zoom: u32, destination: ExportDestination }`, `TimelapseFormat { Gif { loop_count: u32 }, PngSequence }`.
- **Result:** `JobId`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:anim.timelapse_not_found`, `err:anim.timelapse_invalid`, `err:anim.query_limit_exceeded`, `err:export.path_invalid`.
- **Undo:** none: writes files outside the document (effects `eff:Job` and `eff:WriteFiles`).
- **Surfaces:** MCP `anim_timelapse_export`; CLI `eidovra anim timelapse-export`; UI `ui:panel.anim_timelapse` ("Export").

The GIF encoder and its palette rules are ASE's (`cmd:sprite.export_file`, formats/); frames use the sprite's palette for indexed sprites and the same quantisation as that command for others. A video container is not produced in version 1 (ledger WG-6849-anim-5). Loss on export
(GIF 256 colours, 10 ms delays) is reported in the job result, never silent.

## 4. Requirements

### REQ-ANI-140 — Paint advance is a pure plan sent as one envelope

- **Statement:** The paint advance plan of §2.1 is a function of the sprite, layer, frame and setting; a stroke and its plan are one envelope and one undo step; a derived layer is refused; an existing drawing is never overwritten by a hold.
- **Priority:** must

#### AC-ANI-140.1 — Plan rules

- **Criterion:** For a sprite of 6 frames (0 to 5) with `hold` 2, `step` 2, scope WholeSprite and at_end `Create`: a stroke at frame 1 yields `[LinkCel(1 to 2)]` and `next_frame` 3; at frame 4 yields `[CreateFrame(6), LinkCel(4 to 5)]` and `next_frame` 6; at frame 5 yields `[CreateFrame(6), CreateFrame(7), LinkCel(5 to 6)]` and `next_frame` 7; with frame 2 occupied on the layer, a stroke at frame 1 yields no `LinkCel` and `next_frame` 3.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-140.2 — One undo step

- **Criterion:** One stroke with auto-advance that creates 2 frames and links 1 cel yields exactly one envelope and one undo entry; undo restores the original frame count, cels and the stroke's pixels; the cursor stays at the frame it was moved to (session state, not undone).
- **Verification:** integration
- **Class:** exact

#### AC-ANI-140.3 — Refusals

- **Criterion:** A plan on a derived layer, on a locked layer, and one that would exceed `MAX_FRAMES` is each refused with `err:anim.paint_advance_invalid` (`reason` `layer`, `layer`, `frame_limit`) before any action is sent; with `at_end` `Stop` at the last frame the plan has no action and `next_frame` is `None`; with `Wrap`, a 6-frame sprite, `step` 2 and frame 5, `next_frame` is 1.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-140.4 — Settings leave no history

- **Criterion:** 100 `cmd:anim.set_paint_advance` commands leave the undo count and revision unchanged.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-141 — A timelapse stores revisions, pins them and captures only edits of its sprite

- **Statement:** A timelapse holds a bounded list of captured revisions, pins them against compaction, captures a new revision only when it changes the recorded sprite (and respects `min_interval_ms`), is never itself a revision, and releases its pins when deleted.
- **Priority:** must

#### AC-ANI-141.1 — Capture rule

- **Criterion:** While recording sprite S, a revision that changes only another sprite is not captured; two revisions of S 50 ms apart with `min_interval_ms` 200 leave one capture (the later); undo and redo add no capture; one capture per qualifying revision otherwise.
- **Verification:** integration
- **Class:** exact

#### AC-ANI-141.2 — Pins

- **Criterion:** After 100 captures, forcing history compaction leaves all 100 revisions loadable; after `cmd:anim.timelapse_delete` a compaction removes those not otherwise retained; the 100,001st capture is refused with `err:anim.timelapse_limit_exceeded` and the earlier 100,000 remain.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-142 — The plan is integer pacing and playback is exact

- **Statement:** `qry:anim.timelapse_plan` computes the held frames by the integer rules of §3, and each plan frame's image is the canonical composite at its capture's revision, identical on every play.
- **Priority:** must

#### AC-ANI-142.1 — Pacing

- **Criterion:** For captures at 0, 1,000, 1,500 and 7,000 ms, `fps` 10, `Realtime`, no cap: holds 10, 5 and 55 and 1 for the last capture, total 71 frames; with `idle_cap_ms` 2,000: holds 10, 5, 20 and 1, total 36; `EvenlySpaced`: holds 1, 1, 1, 1; `Duration { 4000 }` with no cap: holds 6, 3, 31 and 1 (the first three sum to 40).
- **Verification:** unit
- **Class:** exact

#### AC-ANI-142.2 — Repeatable images

- **Criterion:** `qry:anim.timelapse_frame` for the same capture and zoom returns the same request hash on two calls and, once ready, byte-identical pixels; pixels at zoom 4 equal nearest-neighbour replication of zoom 1 with zero differences.
- **Verification:** property
- **Class:** exact

### REQ-ANI-143 — Export reports loss

- **Statement:** A timelapse exports as an animated GIF or a PNG sequence from its plan; the job's result lists every loss (palette reduction, delay rounding) instead of hiding it.
- **Priority:** should

#### AC-ANI-143.1 — Export result

- **Criterion:** Exporting a 71-frame plan at `fps` 10 as GIF writes one file with 71 frames, delays of 100 ms, and a result whose loss list names palette reduction when the sprite is not indexed and delay rounding when `1000 / fps` is not a multiple of 10; as PNG sequence it writes 71 files named by the zero-padded plan frame index.
- **Verification:** integration
- **Class:** exact

### TEST-ANI-140 — Paint advance
- **Verifies:** AC-ANI-140.1, AC-ANI-140.2, AC-ANI-140.3, AC-ANI-140.4
- **Method:** unit

### TEST-ANI-141 — Timelapse record
- **Verifies:** AC-ANI-141.1, AC-ANI-141.2
- **Method:** integration

### TEST-ANI-142 — Timelapse plan, frames and export
- **Verifies:** AC-ANI-142.1, AC-ANI-142.2, AC-ANI-143.1
- **Method:** unit

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:anim.paint_advance_invalid` | A paint advance setting is out of range, or the plan is refused (`reason`: `layer`, `frame_limit`, `step`, `hold`). | `reason` | REQ-ANI-140 |
| `err:anim.timelapse_invalid` | A timelapse field or plan parameter is out of range, or a capture index is outside the list. | `field` | REQ-ANI-141 |
| `err:anim.timelapse_limit_exceeded` | The project holds `MAX_TIMELAPSES_PER_PROJECT` timelapses, or one holds `MAX_TIMELAPSE_CAPTURES` captures. | `limit` | REQ-ANI-141 |
| `err:anim.timelapse_not_found` | No timelapse with that id. | `timelapse` | REQ-ANI-141 |
| `err:anim.timelapse_not_recording` | The timelapse is stopped. | `timelapse` | REQ-ANI-141 |
| `err:anim.timelapse_active` | A timelapse of the document is already recording. | `timelapse` | REQ-ANI-141 |
