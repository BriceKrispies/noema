# Baking animation to pixel frames, and corrections that survive re-baking

Owner: ANI. Subsystem index: [index.md](index.md). Render bindings and canonical rendering are REN ([../rendering/camera.md](../rendering/camera.md) §5, [../rendering/commands.md](../rendering/commands.md));
pixel overrides, reconciliation, conflicts and detach are EDIT ([../editor/non-destructive/](../editor/non-destructive/index.md)); derived layers, frames and cels are ASE
([../editor/pixel-editor/selection/derived-layers.md](../editor/pixel-editor/selection/derived-layers.md)). Key baking (`anim.bake`, procedural and recorded channels to keys) is [drivers.md](drivers.md) §3 and is a different operation.
The frame sources of a mixed timeline are [unified-timeline.md](unified-timeline.md) §3.

**Shared model (WG-6849 integration, ADR-1513).** Frame identity by source time, drift as an advisory state of an applied correction, parked corrections and the re-bake cases are those of `architecture/derived-content.md` §6.2, §6.3 and §6.5. The rules C1 to C8 below are the animation-domain instance of that model (time map, accepted sources, frame mapping); where a rule here and `derived-content.md` differ, `derived-content.md` governs. `accepted_sources` is the per-frame record behind `Applied(Drifted)` and is reset by `cmd:override.accept_drift`.

An asset animated by skeletal, interpolated, procedural or recorded channels is turned into traditional pixel-art frames by **a render binding of the asset and its clip to a sprite**, which already exists: the sprite's derived layer receives the canonical render of every frame of the binding's range,
and manual pixel edits anchored to those frames live in EDIT's override layers and are composed over the render as tier 4 (REN camera.md §5; EDIT precedence.md §5). This file adds no second baking mechanism and no second correction store (ADR-1304). It adds what
animation needs on top: a time map from sprite frames to clip time, one command that sets the whole thing up, the rules that say what a correction means when its source changes, and the commands to review, move, promote and discard corrections.

## 1. Terms

- **Pixel bake** (`term:pixel-bake`): A render binding whose source is an asset with a clip, bound to a sprite's derived layer, together with its frame time map and acceptance record. Its frames are derived data and are re-rendered on demand.
- **Correction** (`term:pixel-correction`): An Active EDIT pixel entry anchored to one frame of a pixel bake: a patch of pixels painted by hand over the derived render.
- **Drift** (`term:correction-drift`): The state of a frame that has corrections and whose source render has changed since the frame's corrections were last accepted. Drift is advisory; it deletes and parks nothing.
- **Acceptance** (`term:correction-acceptance`): The act of recording, for a frame, the request hash of the render its corrections were judged against.
- **Frame time map** (`term:frame-time-map`): The function from a sprite frame of a binding's range to a clip time.

## 2. Frame time map

REN's rule is that frame `f` of a binding renders at the frame's start time in the sprite timeline (camera.md §5, FrameRange). A pure render of a clip that starts at its time 0 on the sprite's first frame needs an origin and a speed, which a stored binding does not carry. ANI therefore
defines the map, and REN stores its two inputs in the binding's asset source (requested of REN, ADR-1304):

```rust
pub struct FrameTimeMap {
    pub origin: TimeUs,          // clip time at the first frame of the binding's range; 0 ..= MAX_CLIP_DURATION_US
    pub speed_permille: u32,     // MIN_SPEED_PERMILLE ..= MAX_SPEED_PERMILLE
}

// clip time of sprite frame f of binding b, an exact integer:
// clip_time(b, f) = origin + floor((frame_start_us(sprite, f) − frame_start_us(sprite, range.first)) × speed_permille / 1000)
```

The clip time is then mapped by the clip's own loop mode (time.md §2), so a looping walk cycle baked over a longer frame range repeats. `FrameTimeMap` defaults to `origin = 0`, `speed_permille = 1000`. Changing the sprite's frame durations changes `frame_start_us`, so the time map follows retiming without an edit
to the binding (and the affected frames drift, §5).

## 3. Acceptance record

The binding carries `accepted_sources: OrdMap<u32, ContentHash>` (REN field, requested; written only by the commands of this file, like `detached_frames` is written only by EDIT): for a frame index, the request hash of the frame's render at the last acceptance.
A frame has no entry until it is first accepted. Every frame of a new bake is accepted when the bake is created (it has no corrections yet), so an entry is present for every frame of the range and a correction painted later is judged against the render that was on screen when it was painted
(§5, rule C1).

## 4. Setting a bake up

### cmd:anim.bake_pixels — Bake an asset's animation into the frames of a sprite

- **Satisfies:** REQ-ANI-130
- **Payload:** `AnimCommand::BakePixels` — `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, asset: Id<Asset>, clip: Id<Clip>, camera: Camera, range: FrameRange, time_map: FrameTimeMap, timing: FrameTiming, layer_name: LayerName, output: RenderOutputSpec, shadows: bool }`, with `FrameTiming { Keep, Uniform { duration_ms: u32 }, FromRate { hz: u32 } }` (`Uniform`: 1 ..= 65,535 ms; `FromRate`: 1 ..= 1,000 Hz, duration `round_half_even(1000 / hz)` ms, at least 1).
- **Result:** `BakeReceipt { binding: Id<RenderBinding>, layer: Id<Layer>, frames_created: u32, job: JobId }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:sprite.not_found`, `err:asset.not_found`, `err:clip.not_found`, `err:anim.bake_invalid` (`field`), `err:anim.bake_has_derived_layer` (the sprite already has a derived layer: use `cmd:anim.bake_set_source`), `err:render.invalid_view`, `err:anim.bake_limit_exceeded`, `err:layer.invalid_name`.
- **Undo:** One step removes the binding, the derived layer and every frame the command created (the frames' durations changed by `timing` are restored). The job is cancelled.
- **Surfaces:** MCP `anim_bake_pixels`; CLI `eidovra anim bake-pixels`; UI `ui:panel.anim_bake` ("Bake to frames" button).

One transaction runs, in order: (1) `timing` is applied: `Keep` leaves durations; the others create missing frames up to `range.last`, with the given duration, and set the duration of every frame of the range to it; (2) `cmd:image.create_derived_layer` with `layer_name`; (3) `cmd:render.binding_create`
with `source: Asset { asset, clip: Some(clip), pose: None, recording: None }`, the `time_map`, and the camera, range, output and shadows given; (4) every frame of the range gets `accepted_sources` set from `qry:render.cache_status` request hashes; (5) one `cmd:render.canonical` job is requested. If any step fails the whole command fails and the document is
unchanged. The command names no pixels: they appear when the job completes.

The work bound is `MAX_BAKE_FRAMES` (65,536 for the key baker) and REN's `FrameRange` bound (4,096 frames); the stricter applies (`err:anim.bake_limit_exceeded`).

### cmd:anim.bake_set_source — Change the clip, asset, time map or range of a bake

- **Satisfies:** REQ-ANI-130
- **Payload:** `AnimCommand::BakeSetSource` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, clip: Option<Id<Clip>>, time_map: Option<FrameTimeMap>, range: Option<FrameRange> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:clip.not_found`, `err:anim.bake_invalid`, `err:render.invalid_view`.
- **Undo:** One step restores the previous source fields.
- **Surfaces:** MCP `anim_bake_set_source`; CLI `eidovra anim bake-source`; UI `ui:panel.anim_bake` (clip drop-down, time map fields, range fields).

The command is `cmd:render.binding_update` restricted to these three fields. It does not change `accepted_sources`, so every frame whose request hash changes is drifted if it has corrections (§5). A narrowed range parks the corrections of the removed frames as `FrameRemoved` by EDIT reconciliation (never deleted).

### cmd:anim.rebake — Re-render stale frames of a bake

- **Satisfies:** REQ-ANI-131
- **Gating:** REQ-ANI-131
- **Effects:** eff:Job
- **Limits:** none
- **Payload:** `AnimCommand::Rebake` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frames: Option<FrameRange> }`.
- **Result:** `JobId`, or `None` when every requested frame is already current.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:anim.bake_invalid` (`frames` outside the binding's range).
- **Undo:** none: a render changes only the derived store, never the document (contracts §3). The job can be cancelled.
- **Surfaces:** MCP `anim_rebake`; CLI `eidovra anim rebake`; UI `ui:panel.anim_bake` ("Re-bake"), `ui:panel.timeline` (context menu on a derived cel).

Only frames whose derived entry is absent or whose hash differs are rendered (`qry:render.cache_status`); detached frames are skipped (REN). Re-baking never touches an override entry.

## 5. What a correction means when its source changes

A correction is a pixel replacement under a coverage mask (EDIT `PixelEdit`), anchored to `(binding, source time)` (`architecture/derived-content.md` 6.2). Rules (ADR-1304):

| Rule | Statement |
|---|---|
| C1 | A correction is stored by `cmd:override.pixel_paint` and nowhere else; ANI keeps no copy of corrected pixels. |
| C2 | A change to the animation, rig, mesh, materials, art direction, clip, time map or frame durations that changes the request hash of a frame leaves that frame's Active corrections Active and applied: tier 4 is composed over the new render (EDIT precedence.md §5). Nothing is deleted and nothing is parked. |
| C3 | A frame that has at least one Active correction and whose request hash differs from `accepted_sources[frame]` is **drifted**. Drift is reported by `qry:anim.correction_status`, shown in the timeline and the bake panel, listed in exports as a warning, and never blocks any command. |
| C4 | A change to the binding's view (camera, projection, sprite, colour mode, source asset or clip identity) changes `view_hash`; EDIT parks the corrections as `ViewChanged` and the conflict commands resolve them (EDIT reconciliation.md §2). A narrowed range parks as `FrameRemoved`; a deleted binding as `BindingRemoved`. Parked entries are preserved. |
| C5 | A correction ends only by an explicit command: `cmd:override.entry_remove` (discard), `cmd:anim.correction_promote` (move to a hand-drawn layer), `cmd:bake.raster_detach` (freeze the frame to plain pixels), or `cmd:conflict.discard`. |
| C6 | Painting a new correction on a frame that is `Drifted` does not accept it: `override.accept_drift` is the only way back to `Applied` (`architecture/derived-content.md` 6.3). Painting is `override.pixel_paint`; the UI may send `cmd:anim.correction_accept` for the frame in the same envelope only when the artist chose Accept in the paint dialog, and that is then one explicit command in the transaction, listed in the dry run. |
| C7 | `cmd:anim.bake_remove` of a bake that has any Active or parked correction is refused (`err:anim.bake_has_corrections`); the caller first promotes, detaches or discards them. |
| C8 | Undo and redo restore documents; derived frames are recomputed from the restored values, and drift is recomputed from the restored `accepted_sources`. |

The unconditional safe path is also available: pixels drawn on a plain authored layer above or below the derived layer are untouched by every source change, since they are not derived (unified-timeline.md §3).

### qry:anim.correction_status — Review corrections of a bake

- **Satisfies:** REQ-ANI-132
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frames: Option<FrameRange> }`.
- **Result:** `Vec<CorrectionRow>`, one per frame of the range that has an entry, a detached flag or a request hash, ordered by frame, with `CorrectionRow { frame: u32, state: CorrectionState, active: u32, parked: u32, covered_pixels: u32, redundant_pixels: u32, request_hash: ContentHash, accepted_hash: Option<ContentHash> }` and `CorrectionState { Clean, Corrected, Drifted, Detached }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`.

`Clean`: no correction and not detached. `Corrected`: Active corrections and `request_hash == accepted_hash`. `Drifted`: Active corrections and the hashes differ (or `accepted_hash` is absent). `Detached`: the frame is in `detached_frames`. `redundant_pixels` counts covered pixels whose correction value
equals the current derived pixel (so the correction no longer changes it); it is 0 when the derived frame is not in the store (the row's `request_hash` is still given and a render is requested by `cmd:anim.rebake`).

### cmd:anim.correction_accept — Accept the current source for frames

- **Satisfies:** REQ-ANI-132
- **Payload:** `AnimCommand::CorrectionAccept` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frames: Vec<u32> }`, 1 ..= 4,096 distinct frames of the range.
- **Result:** `u32`, the number of frames whose record changed.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:anim.bake_invalid` (a frame outside the range or a duplicate).
- **Undo:** One step restores the previous acceptance hashes.
- **Surfaces:** MCP `anim_correction_accept`; CLI `eidovra anim correction-accept`; UI `ui:panel.anim_bake` ("Accept" on a drifted row), `ui:panel.timeline` (context menu "Accept corrections").

### cmd:anim.correction_transfer — Move corrections between frames

- **Satisfies:** REQ-ANI-133
- **Payload:** `AnimCommand::CorrectionTransfer` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, moves: Vec<FrameMove { from: TimeUs, to: TimeUs }>, on_conflict: TransferPolicy, confirm_lose: u32 }`, `TransferPolicy { Refuse, Replace, Merge }`, 1 ..= 4,096 moves. A `FrameMove` maps source times, not frame numbers: `from` and `to` are source times (clip-local sampling times, `architecture/derived-content.md` 6.2), and a correction is anchored to the source time of its frame, so a move re-anchors it to the source time `to`. `confirm_lose` is the number of Active destination entries that `Replace` removes or `Merge` writes over, the count the dry run reports; it is 0 under `Refuse`.
- **Result:** `u32`, the number of entries moved.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:anim.bake_invalid`, `err:anim.correction_target_occupied` (`Refuse` and a destination frame already has an Active entry), `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** One undo step restores every moved entry and every destination entry that `Replace` or `Merge` removed or overwrote.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when `on_conflict` is `Replace` or `Merge`; removes the Active entries of the destination frames that `Replace` removes and `Merge` overwrites; the dry run reports the counts by kind (entries per layer) and the ids in ascending order.
- **Surfaces:** MCP `anim_correction_transfer`; CLI `eidovra anim correction-transfer`; UI `ui:panel.anim_bake` (drag a correction row to another frame), `ui:panel.timeline` (drag with the correction modifier).

For each move, the Active pixel entries anchored to source time `from` of the layers of the binding are re-anchored to source time `to` (their `view_hash` is unchanged, the source time is the anchor's only changed field). With `Replace`, the destination's Active entries are removed first; with `Merge`, the moved entry is written over the destination's by the tier-4 order
(later key wins). `from` may equal no `to` twice (a swap is two moves). The source time keeps no entry. The destination is accepted (rule C6). The operation is the way to follow a retimed animation: when the artist reorders what a frame shows, the corrections move with the drawings they were painted over.

### cmd:anim.correction_promote — Move corrections to a hand-drawn layer

- **Satisfies:** REQ-ANI-134
- **Payload:** `AnimCommand::CorrectionPromote` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frames: Vec<u32>, layer: PromoteTarget }`, `PromoteTarget { New { name: LayerName, above_derived: bool }, Existing(Id<Layer>) }`.
- **Result:** `PromoteReceipt { layer: Id<Layer>, cels_written: u32, entries_removed: u32 }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:anim.bake_invalid`, `err:layer.not_found`, `err:layer.invalid_name`, `err:layer.limit_exceeded`, `err:anim.promote_target_invalid` (an existing layer that is derived, locked or not an image layer).
- **Undo:** One step removes the written cels and layer and restores the entries.
- **Surfaces:** MCP `anim_correction_promote`; CLI `eidovra anim correction-promote`; UI `ui:panel.anim_bake` ("Promote to layer"), `ui:panel.timeline` (context menu "Corrections to layer").

For each frame, the covered pixels of the Active entries (composed in tier-4 order) are written into one cel of the target layer at that frame, with transparent elsewhere; the entries are then removed. The result is pixel-identical to the composed render of the frame (the layer sits directly above the derived layer when `above_derived`), so promoting changes no
composed pixel (AC-ANI-134.1). After promotion the pixels belong to the hand-drawn layer and are subject to no source change.

### cmd:anim.bake_remove — Remove a bake

- **Satisfies:** REQ-ANI-135
- **Payload:** `AnimCommand::BakeRemove` — `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, derived_layer: DerivedLayerFate }`, `DerivedLayerFate { Delete, DetachAll }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:render.not_found`, `err:anim.bake_has_corrections`.
- **Undo:** One step restores the binding, the layer and the acceptance record.
- **Surfaces:** MCP `anim_bake_remove`; CLI `eidovra anim bake-remove`; UI `ui:panel.anim_bake` ("Remove bake").

`Delete` deletes the binding and the derived layer; `DetachAll` first runs `cmd:bake.raster_detach` for every frame of the range, keeping the pixels as plain raster cels, then deletes the binding. Both refuse when rule C7 applies.

## 6. Reading a bake

### qry:anim.bake_list — List the pixel bakes of a document

- **Satisfies:** REQ-ANI-130
- **Parameters:** `{ project: Id<Project>, document: Id<Document> }`.
- **Result:** `Vec<BakeSummary { binding: Id<RenderBinding>, sprite: Id<Sprite>, layer: Id<Layer>, asset: Id<Asset>, clip: Option<Id<Clip>>, range: FrameRange, time_map: FrameTimeMap, corrected: u32, drifted: u32, detached: u32 }>` ordered by binding id.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found.

## 7. Limits

| Name | Value | Unit | Enforced by | Error |
|---|---|---|---|---|
| `MAX_TRANSFER_MOVES` | 4,096 | moves per command | `anim.correction_transfer` | `err:anim.bake_invalid` |
| `MAX_PROMOTE_FRAMES` | 4,096 | frames per command | `anim.correction_promote` | `err:anim.bake_invalid` |

## 8. Requirements

### REQ-ANI-130 — Pixel baking is one render binding with a time map

- **Statement:** `cmd:anim.bake_pixels` creates in one transaction the frames, the derived layer, the render binding with its frame time map, and the acceptance record, and requests the render job; skeletal, interpolated, procedural and recorded clips bake by the same path; a failure leaves the document unchanged.
- **Priority:** must

#### AC-ANI-130.1 — Time map

- **Criterion:** For a sprite of 8 frames of 100 ms, a binding range 2..=7, `origin` 1,000,000 µs and `speed_permille` 2000, the clip times of frames 2 to 7 are 1,000,000, 1,200,000, 1,400,000, 1,600,000, 1,800,000 and 2,000,000 µs; with `speed_permille` 500 they are 1,000,000, 1,050,000, 1,100,000, 1,150,000, 1,200,000 and 1,250,000 µs.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-130.2 — One transaction

- **Criterion:** `cmd:anim.bake_pixels` on a sprite with 1 frame, `timing` `Uniform { 80 }` and a range of 12 frames creates 11 frames of 80 ms (and sets the first to 80 ms), one derived layer, one binding and 12 acceptance entries, produces one undo entry, and one undo restores the sprite to its single original frame with its original duration; a refused call (for example a sprite that already has a derived layer) leaves the document byte-equal.
- **Verification:** integration
- **Class:** exact

#### AC-ANI-130.3 — Every clip kind bakes

- **Criterion:** For one clip with a Keys channel (skeletal), one with a Procedural sine channel, one with a Recorded channel and one with an interpolated Bezier channel, `cmd:anim.bake_pixels` followed by completion of the render job yields, for frames 0 and 3, derived pixels equal to those of a direct `cmd:render.canonical` of the same asset at the time-map clip time, with zero differing pixels.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-131 — Re-baking renders only what changed and touches no correction

- **Statement:** `cmd:anim.rebake` renders only frames whose derived entry is absent or stale, skips detached frames, never edits the document, and leaves every override entry byte-identical.
- **Priority:** must

#### AC-ANI-131.1 — Minimal and non-destructive

- **Criterion:** After editing one key of the clip that changes the render of exactly frames 4 and 5 of a 12-frame bake, `cmd:anim.rebake` requests a job covering exactly frames 4 and 5; the override layers' serialized bytes and the undo count are equal before and after the command; frame 3 (detached) is never rendered.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-132 — Drift is reported, not acted on

- **Statement:** A frame with Active corrections is `Drifted` exactly when its current request hash differs from its accepted hash; drift changes no entry and blocks no command; painting a correction accepts its frame; acceptance is explicit otherwise.
- **Priority:** must

#### AC-ANI-132.1 — State table

- **Criterion:** For 1,000 generated bakes (random frames, random corrections, random source edits), each row of `qry:anim.correction_status` equals the table of §5: `Detached` when in `detached_frames`; else `Drifted` when it has Active corrections and `request_hash != accepted_hash`; else `Corrected` when it has Active corrections; else `Clean`.
- **Verification:** property
- **Class:** exact

#### AC-ANI-132.2 — Source edits never remove corrections

- **Criterion:** After each of: a key edit, a skeleton rest edit, a material edit, an art direction change, a frame duration edit and a time-map edit, the set of override entries (keys, anchors, payload bytes) is identical to the set before, the corrected frames are `Drifted` where their hash changed, and `qry:render.cache_status` shows the frames stale; `cmd:anim.correction_accept` makes them `Corrected` and changes nothing else.
- **Verification:** integration
- **Class:** exact

#### AC-ANI-132.3 — View change parks, never deletes

- **Criterion:** Changing the binding's camera view size parks every correction of the binding as `ViewChanged` (EDIT) with the entry count unchanged, `cmd:anim.bake_remove` is refused with `err:anim.bake_has_corrections` while any entry, parked or Active, exists, and `cmd:conflict.keep` or `cmd:conflict.discard` is the way out.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-133 — Corrections follow retimed frames by explicit transfer

- **Statement:** `cmd:anim.correction_transfer` re-anchors the Active pixel entries of one frame to another atomically under a stated collision policy and accepts the destination frame.
- **Priority:** should

#### AC-ANI-133.1 — Move and policies

- **Criterion:** Moving frame 2's two entries to empty frame 6 leaves frame 2 with none and frame 6 with the same payload bytes; moving onto a frame with an entry is `err:anim.correction_target_occupied` under `Refuse`, replaces under `Replace`, and with `Merge` the composed pixels equal the later entry written over the earlier; a swap of frames 1 and 2 as two moves in one command exchanges the entries; a `confirm_lose` that differs from the dry-run count under `Replace` or `Merge` is refused with `err:destructive.confirm_mismatch` and changes nothing (frame numbers here stand for their source times).
- **Verification:** unit
- **Class:** exact

### REQ-ANI-134 — Promotion preserves the composed pixels

- **Statement:** `cmd:anim.correction_promote` writes the composed correction pixels of each frame into cels of a plain layer and removes the entries, and the composed frame is pixel-identical before and after.
- **Priority:** must

#### AC-ANI-134.1 — Identical composition

- **Criterion:** For 200 generated bakes with 1 to 4 corrections per frame (replace and clear patches), the composed sprite frame (layers composited by ASE) has zero differing pixels before and after promotion into a new layer above the derived layer, the entry count of the promoted frames is 0 afterwards, and one undo restores the entries and removes the layer.
- **Verification:** property
- **Class:** exact

### REQ-ANI-135 — Removing a bake never loses pixels

- **Statement:** `cmd:anim.bake_remove` is refused while any correction exists; `DetachAll` keeps every frame's composed pixels as plain cels.
- **Priority:** must

#### AC-ANI-135.1 — Detach keeps pixels

- **Criterion:** `DetachAll` on a 12-frame bake with no corrections leaves a plain layer whose 12 cels equal the previous composed derived frames pixel for pixel and removes the binding; `Delete` removes the derived layer; both are refused with `err:anim.bake_has_corrections` when one entry exists.
- **Verification:** integration
- **Class:** exact

### TEST-ANI-130 — Pixel bake
- **Verifies:** AC-ANI-130.1, AC-ANI-130.2, AC-ANI-130.3, AC-ANI-131.1
- **Method:** integration

### TEST-ANI-132 — Corrections and drift
- **Verifies:** AC-ANI-132.1, AC-ANI-132.2, AC-ANI-132.3
- **Method:** integration

### TEST-ANI-133 — Transfer, promote and remove
- **Verifies:** AC-ANI-133.1, AC-ANI-134.1, AC-ANI-135.1
- **Method:** property

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:anim.bake_has_corrections` | The bake has Active or parked pixel corrections. | `active`, `parked` | REQ-ANI-135 |
| `err:anim.bake_has_derived_layer` | The sprite already has a derived layer. | `sprite` | REQ-ANI-130 |
| `err:anim.correction_target_occupied` | A destination frame already has Active corrections and the policy is `Refuse`. | `frame` | REQ-ANI-133 |
| `err:anim.promote_target_invalid` | The target layer is derived, locked or not an image layer. | `layer` | REQ-ANI-134 |
