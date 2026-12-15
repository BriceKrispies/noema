# Errors: ANI error codes

Owner: ANI. Subsystem index: [index.md](index.md). Error model: `architecture/commands.md` §4 and contracts §16. Every
code below is an `err:` identifier defined by a table row (identifiers.md §3.2). The typed Rust error enums map one to one
onto these codes (one enum per namespace: `ClipError`, `KeyError`, `CurveError`, `AnimError`, `AnimstateError`). Each
`CommandError` carries `details` as listed in the Details column. A command's `Errors` field names the codes it can return;
codes owned by other areas (`err:validate.*`, `err:project.*`, `err:document.*`, `err:asset.*`, `err:node.*`) are referenced
there and not repeated here.

## 1. Clip, key and curve codes

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:clip.not_found` | No clip with that id in the document. | `clip` | REQ-ANI-002 |
| `err:clip.invalid_name` | A clip, channel or event name fails the grammar or length rule. | `name`, `reason` | model.md §1 |
| `err:clip.duration_invalid` | Duration outside `1..=MAX_CLIP_DURATION_US`. | `duration` | REQ-ANI-002 |
| `err:clip.duration_below_keys` | A key or event lies beyond the new duration. | `time`, `limit` | clip-commands §3 |
| `err:clip.additive_ref_out_of_range` | `additive_ref` outside `0..=duration`. | `additive_ref`, `duration` | model.md §1 |
| `err:clip.limit_exceeded` | A per-clip, per-document or expansion limit is reached. | `limit`, `actual` | limits.md |
| `err:clip.channel_not_found` | No channel with that id in the clip. | `channel` | clip-commands §1 |
| `err:clip.target_invalid` | Unknown object, undeclared owner parameter, a kind the target does not allow, or a bone part other than `Translation` or `Rotation` (reason `bone_scale_unsupported` for a scale part, model.md `BonePart`). | `target`, `reason` | REQ-ANI-004 |
| `err:clip.driver_kind_mismatch` | The driver's shape is not allowed for the target's value kind (model.md, driver shape table). | `target_kind`, `driver` | ADR-0667, REQ-ANI-003 |
| `err:clip.duration_below_reference` | A new duration would put a state's `cycle_offset` or an `AtTime` exit of a transition from a state of the clip beyond the clip. | `state`, `limit` | state-machine.md §1, clip-commands §3 |
| `err:clip.duplicate_target` | Two enabled channels of one clip (or one layer) would drive the same target. | `target`, `channels` | REQ-ANI-005 |
| `err:clip.value_kind_mismatch` | A value's kind differs from the target's kind. | `expected`, `actual` | REQ-ANI-004 |
| `err:clip.driver_invalid` | A procedural or recorded driver parameter is out of range or non-finite. | `field`, `reason` | drivers.md §1, §2 |
| `err:clip.event_not_found` | No event with that id in the clip. | `event` | REQ-ANI-008 |
| `err:clip.event_time_out_of_range` | Event time outside `0..=duration`. | `time`, `duration` | REQ-ANI-008 |
| `err:clip.event_name_invalid` | Event name fails `[a-z][a-z0-9_]*` or length 1..=64. | `name` | model.md §1 |
| `err:clip.event_payload_invalid` | Text payload longer than 256 bytes or containing control characters. | `length` | model.md §1 |
| `err:clip.in_use` | The clip is referenced by a layer or a state. | `referrers` | REQ-ANI-009 |
| `err:clip.sprite_tag_invalid` | The sprite is not in the document, or the tag is not a tag of the sprite. | `sprite`, `tag` | drivers.md §5 |
| `err:clip.retarget_unmapped` | A channel has no destination target, or its driver cannot be retargeted. | `channel`, `reason` | REQ-ANI-050 |
| `err:key.not_found` | No key with that id in the channel. | `key` | REQ-ANI-003 |
| `err:key.time_occupied` | Another key of the channel already has that time. | `time` | REQ-ANI-003 |
| `err:key.time_out_of_range` | Key time outside `0..=duration`, or a factor outside `1..=16000` permille. | `time`, `limit` | REQ-ANI-003 |
| `err:key.value_invalid` | A value component is NaN or infinite, a quaternion is not unit within `GEO_EPS_UNIT` (the Quat key rule of retarget-onion-playback.md §1.1; `reason` = `quaternion_not_unit`), a colour component is not an integer or is outside `0..=255` (reason `colour_not_integer` or `colour_out_of_range`, curves.md §2.3), a sprite opacity is outside `0..=255`, or an enum value is out of range. | `component`, `reason` | REQ-ANI-025 |
| `err:key.curve_not_allowed` | The curve is not allowed for the key's value kind. | `kind`, `curve` | REQ-ANI-018 |
| `err:key.frame_invalid` | A `Frame` value is not a frame of the target sprite. | `frame`, `sprite` | REQ-ANI-006 |
| `err:key.driver_not_keys` | A key command or a key query addressed a procedural or recorded channel. | `channel`, `driver` | drivers.md §4 |
| `err:key.limit_exceeded` | Keys per channel (`MAX_KEYS_PER_CHANNEL`) or per clip (`MAX_KEYS_PER_CLIP`) reached. | `limit`, `actual` | limits.md |
| `err:curve.handle_out_of_range` | A handle leaves the bounds of curves.md §2.3, or a derived handle is not finite. | `segment`, `handle`, `limit` | REQ-ANI-020 |
| `err:curve.tangent_mode_invalid` | A `Free` tangent is set where the value kind has no Bezier segments (Quat, discrete kinds). | `kind` | REQ-ANI-020 |
| `err:curve.tolerance_invalid` | Tolerance NaN, infinite, negative, or above `1e6`. | `tolerance` | REQ-ANI-023 |
| `err:curve.simplify_requires_linear` | Key reduction was asked on a channel with a Constant or Bezier segment. | `channel` | curves.md §6 |
| `err:curve.simplify_limit` | Key reduction input has more than `MAX_SIMPLIFY_POINTS` (8,192) keys. | `limit`, `actual` | REQ-ANI-023 |
| `err:curve.solve_unconverged` | The Bezier time solve did not meet `tol(Δ)` within its iteration bound (curves.md §2.2). | `segment`, `tolerance` | REQ-ANI-019, ADR-0662 |
| `err:curve.samples_limit` | `count` for `qry:curve.samples` outside `2..=4096`. | `count` | queries.md §3 |

## 2. Anim (binding, layer, bake, playback) codes

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:anim.not_found` | The asset has no `AnimationBinding`. | `asset` | REQ-ANI-007 |
| `err:anim.binding_exists` | The asset already has a binding. | `asset` | REQ-ANI-007 |
| `err:anim.in_use` | The binding's asset, or a clip, is the target of a playback in the session. | `document` | cmd:anim.unbind, cmd:clip.delete, asset deletion (DATA `asset.delete`, through the check of time.md §4) |
| `err:anim.playback_busy` | `anim.play` names a target different from the playback's target while the playback is `Playing` or `Paused`. The playback is unchanged. | `target`, `state` | cmd:anim.play, time.md §5.3, AC-ANI-013.3 |
| `err:anim.target_not_found` | Playback target is an asset without binding or a clip not in the document. | `target` | cmd:anim.play |
| `err:anim.layer_not_found` | No layer with that id in the binding. | `layer` | REQ-ANI-026 |
| `err:anim.layer_index_out_of_range` | Reorder index is not below the layer count. | `index`, `len` | REQ-ANI-031 |
| `err:anim.layer_limit_exceeded` | More than `MAX_LAYERS_PER_BINDING` (32) layers. | `limit` | limits.md |
| `err:anim.layer_source_invalid` | Source is a clip outside the document, a driver of the wrong shape for its source, or speed/offset not allowed for the source. | `reason` | REQ-ANI-026 |
| `err:anim.binding_asset_mismatch` | A target of the layer or clip lies outside the binding's asset. | `target` | REQ-ANI-007 |
| `err:anim.invalid_name` | Layer name fails the grammar or length rule, or is not unique in the binding. | `name`, `reason` | blending.md §10 |
| `err:anim.invalid_weight` | Layer weight not finite or outside `[0, 1]`. | `weight` | REQ-ANI-027 |
| `err:anim.invalid_mask` | Mask has more than `MAX_MASK_ENTRIES` entries, an entry weight outside `[0, 1]`, or a root outside the asset. | `reason` | REQ-ANI-029 |
| `err:anim.rest_missing` | A blend needs a rest value that the owners did not supply. | `target` | REQ-ANI-032 |
| `err:anim.recording_not_pinned` | A Recorded driver, or `cmd:clip.import_baked`, names a `BakedChannels` object that is in the project store but not pinned, so it cannot be stored. | `source` | ADR-0660, REQ-ANI-042 |
| `err:anim.layer_channel_limit_exceeded` | A procedural or physics layer holds more than `MAX_CHANNELS_PER_LAYER` (256) channels. | `limit`, `actual` | limits.md §1 |
| `err:anim.bake_stale` | A bake or simplify commit names a job whose input clip hash differs from the clip's current hash. | `clip`, `job` | ADR-0664, REQ-ANI-043 |
| `err:anim.job_result_missing` | A commit names a job whose output is not in the derived store (evicted or not finished); the job must run again. | `job` | ADR-0664 |
| `err:anim.recording_unavailable` | A recorded driver or `cmd:clip.import_baked` names a baked source that is absent from the project store, or a source that holds no baked channel for the target and property. | `source`, `target`, `property` | REQ-ANI-042 |
| `err:anim.bake_invalid` | Bake rate or tolerance out of range, duplicate channel, an `AfterIk` target absent (reason `ik_target_absent`), or a baked component index out of range (reason `component_out_of_range`). | `reason`, `channel` | REQ-ANI-043 |
| `err:anim.already_keyed` | A bake (`anim.bake`) or a baked import (`clip.import_baked`) targets a channel that already holds keys. Existing keys are never overwritten. | `channel` | REQ-ANI-043, drivers.md §3.1 |
| `err:anim.bake_limit_exceeded` | Bake request bound: sample count above 1,000,000, above 8,192 with reduction, or channel-samples above 16,000,000 (`MAX_BAKE_WORK`). Key counts are not this code (`err:key.limit_exceeded`). | `limit`, `actual` | REQ-ANI-043 |
| `err:anim.ik_failed` | The IK post-process (RIG `solve_ik`) returned an error for the evaluated output. | `reason` (the RIG error code) | `qry:anim.solved_pose`, blending.md §8, AC-ANI-033.3 |
| `err:anim.onion_spec_invalid` | Onion `before`/`after` above 8, or `step` out of range. | `field`, `value` | REQ-ANI-052 |
| `err:anim.document_not_open` | A playback or session command targets a document that is not open. | `document` | time.md §4 |
| `err:anim.no_playback` | `anim.pause`, `anim.seek`, `anim.step` or `anim.set_speed` targets a document with no `AnimPlayback` (no `anim.play` has run for it). Nothing changes. | `document` | time.md §4, AC-ANI-013.5 |
| `err:anim.playback_time_invalid` | Playhead or time outside `0..=MAX_PLAYHEAD_US`, or an interval with `from >= to`. | `time` | REQ-ANI-013 |
| `err:anim.speed_invalid` | Playback or layer speed outside `1..=8000` permille (state speed uses `err:animstate.speed_invalid`). | `speed_permille` | REQ-ANI-014 |
| `err:anim.no_step_target` | No key time exists in the requested direction. | `direction` | REQ-ANI-016 |

## 3. Animstate codes

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:animstate.not_found` | No machine with that id in the binding. | `machine` | REQ-ANI-034 |
| `err:animstate.state_not_found` | No state with that name in the machine. | `state` | REQ-ANI-034 |
| `err:animstate.state_exists` | A state with that name already exists. | `state` | REQ-ANI-034 |
| `err:animstate.entry_state` | The state is the entry of its machine and cannot be removed. | `state` | REQ-ANI-034 |
| `err:animstate.clip_missing` | A state's clip is not a clip of the document. | `clip` | REQ-ANI-002 |
| `err:animstate.invalid_name` | Machine, state or parameter name fails the grammar or length rule. | `name` | state-machine.md §1 |
| `err:animstate.invalid_machine` | The machine fails validation and cannot become the base. | `rules` | REQ-ANI-034 |
| `err:animstate.speed_invalid` | State speed outside `1..=8000`. | `speed_permille` | REQ-ANI-034 |
| `err:animstate.cycle_offset_invalid` | Cycle offset outside `0..=` the clip duration. | `offset`, `duration` | REQ-ANI-034 |
| `err:animstate.limit_exceeded` | A machine, state, parameter, transition or condition count limit is reached. | `limit`, `actual` | limits.md |
| `err:animstate.param_exists` | A parameter with that name already exists. | `name` | REQ-ANI-035 |
| `err:animstate.param_not_found` | No parameter with that name. | `name` | REQ-ANI-035 |
| `err:animstate.param_in_use` | The parameter is named by a transition condition. | `referrers` | REQ-ANI-035 |
| `err:animstate.param_type_mismatch` | A value or default kind differs from the parameter kind. | `expected`, `actual` | REQ-ANI-035 |
| `err:animstate.param_invalid` | A parameter default or value is non-finite, or a trigger set to false. | `reason` | REQ-ANI-035 |
| `err:animstate.condition_invalid` | Operator or value not allowed for the parameter kind. | `param`, `op` | REQ-ANI-035 |
| `err:animstate.transition_not_found` | No transition with that `(from, to)` pair. | `from`, `to` | REQ-ANI-036 |
| `err:animstate.crossfade_invalid` | Transition duration outside `0..=MAX_CROSSFADE_US`. | `duration` | REQ-ANI-039 |
| `err:animstate.self_transition` | A transition has the same source and target state; the machine refuses it (ADR-0666). | `state` | REQ-ANI-036 |
| `err:animstate.playback_missing` | `animstate.set_param` names an asset that has no playback in the document; a value is set only in a running runtime (ADR-0666). | `asset` | REQ-ANI-035, REQ-ANI-038 |
| `err:animstate.exit_time_invalid` | `AtTime(t)` with `t` outside `0..=` the source clip's duration. | `time`, `duration` | REQ-ANI-037 |
| `err:animstate.in_use` | A state is removed while a playback runtime of the document has it as `current` or as `fade.from` (time.md §5.3). Nothing changes. | `state`, `document` | REQ-ANI-034, AC-ANI-034.3 |
