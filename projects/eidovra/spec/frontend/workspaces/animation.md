# ui:ws.animation — Animation workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-710..719. Mockup: [../mockups/animation.svg](../mockups/animation.svg).

## 1. Purpose

Author animation for an asset and for sprite frames: clips and channels, keys and curves, animation layers and state machines, playback and scrubbing, baking, and frame plans. The workspace is the surface for ANI (`contracts.md` §9.1). Sprite frame animation (an PXL tag becoming a clip, ADR-0650 and ADR-0658) is edited here through the same timeline, so one workspace serves both.

## 2. Default panel arrangement

The default tree of this workspace is `preset(animation)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock, one group (`ui:panel.asset_browser`, `ui:panel.document_hierarchy`), `H[a=260, b=*]`; the centre column `V[a=*, b=400]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.timeline`, `ui:panel.animation_curves`, `ui:panel.anim_audio`, `ui:panel.anim_timelapse`; and the right dock `H[a=*, b=320]`, `V[a=500, b=*]`, holding the group `ui:panel.properties`, `ui:panel.animation_layers`, `ui:panel.anim_motion_paths`, `ui:panel.anim_paint` above the group `ui:panel.animation_states`, `ui:panel.log`, `ui:panel.anim_bake`. WG-6849 added the five tabs and changed no size, so the rectangles below hold with every tab active. The dope sheet is a view of the one timeline (`ui:control.timeline.dopesheet_view`, `ui:control.timeline.scene_view`; the Frames and Dope sheet views share one time axis), the graph tools are controls of `ui:panel.animation_curves` (`ui:control.animation_curves.tools`) and the state graph is a view of `ui:panel.animation_states` (`ui:control.animation_states.graph_view`); none of them is a panel of its own. Audio tracks accept WAV, OGG and MP3. At 1366×768 and 1024×640 the timeline group is 120 high by the floor rule; the user raises it by dragging its splitter (a layout change, not a document change), and the group keeps the playhead, transport and the visible channel rows in a 120-point strip with a vertical scroll.

Primary panel: `ui:panel.timeline`. Diagnostics (events, bake results) is `ui:panel.log`. The Animation layers and Animation states panels are registry rows (`application-shell/panel-registry.md` section 1).

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(animation)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 (step 3, floor rule) | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Asset browser and document hierarchy | 48, 56, 260, 1000 | 48, 56, 260, 688 | 48, 56, 200, 560 |
| DOC group | 313, 56, 1282, 595 | 313, 56, 728, 563 | 253, 56, 542, 435 |
| Viewport | 313, 80, 1282, 571 | 313, 80, 728, 539 | 253, 80, 542, 411 |
| Timeline and animation curves | 313, 656, 1282, 400 | 313, 624, 728, 120 | 253, 496, 542, 120 |
| Properties and animation layers | 1600, 56, 320, 500 | 1046, 56, 320, 500 | 800, 56, 200, 560 |
| Animation states and diagnostics | 1600, 561, 320, 495 | 1046, 561, 320, 183 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 260 − 320 = 1282`; DOC height `995 − 400 = 595`, so the viewport is 571 high; right groups 500 and `995 − 500 = 495`.
- 1366×768: step 3 applies by its floor rule (`index.md` section 10) and no other step does (the width is standard). At the template height the timeline group (400) leaves a DOC height of `683 − 400 = 283` and a viewport of `283 − 24 = 259`, below the 320-point floor. The timeline group becomes 120 high (`BOTTOM_DOCK_MIN_H`), so the DOC height is `683 − 120 = 563` and the viewport is 539 high. Centre width `1308 − 580 = 728`; right groups 500 and `683 − 500 = 183`.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The left dock has one group and no rail; the lower right group becomes the 24-point rail outside the 200-point right dock. Centre width `976 − 200 − 5 − 5 − 200 − 24 = 542`; DOC height `560 − 120 − 5 = 435`. Splitters: x 248 to 253, x 795 to 800, y 491 to 496. The viewport is 542 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Play, Pause, Stop (`cmd:anim.play`, `cmd:anim.pause`, `cmd:anim.stop`), Step back, Step forward (`cmd:anim.step`, key unit, section 9), Speed field in permille (`cmd:anim.set_speed`), Loop mode selector (`cmd:clip.set_timing`; a change while playing takes effect at the next tick by the rule of `animation/time.md` section 5.3), Bind (`cmd:anim.bind`) for an asset without a binding, Bake (`cmd:anim.bake`), Key pose (`cmd:anim.key_pose`), Snap to frame toggle.
- **Tool strip:** Select, Key tool (insert key at click), Curve tool (Bezier handles, shown in the curves panel), Pan, Zoom (timeline scale).
- **Status bar:** playhead time in microseconds and frame index, clip name, loop mode, playback state.

## 4. Task-specific tools

- **Timeline** (`ui:panel.timeline`): one row per channel of the selected clip, grouped by layer. Keys are diamonds; a drag moves selected keys with `cmd:key.move`; Alt-drag copies (`cmd:key.insert` for each copy) on release.
- **Animation curves** (`ui:panel.animation_curves`): value graph of the selected channel with Bezier handles for Free tangents (ADR-0655); tangent modes Auto, Flat, Linear and Free set with `cmd:key.set_curve`.
- **Animation layers** (`ui:panel.animation_layers`): ordered list of layers (ADR-0651 class order shown as a badge), with weight, mask and blend. Reordering uses `cmd:anim.layer_reorder`.
- **Animation states** (`ui:panel.animation_states`): state machine graph (states, transitions, parameters). Parameter changes at runtime use the session command `cmd:animstate.set_param`; definitions use `cmd:animstate.*`.

## 5. Components

```
AnimationWorkspace
├─ ToolOptionsBar: Transport (Play, Pause, Stop, StepBack, StepForward), Speed, Loop, Bind, Bake, KeyPose, Snap
├─ ToolStrip
├─ DockArea
│  ├─ AssetBrowser / DocumentHierarchy
│  ├─ Viewport (posed asset, onion-skinned pose ghosts)
│  ├─ Timeline (Frames view, Dope sheet view, ChannelRows, KeyDiamonds, Playhead, ClipRange) / Curves (CurveView, Handles, GraphTools) / AudioTracks / Timelapse
│  ├─ Properties (clip, channel, key fields) / MotionPaths / AnimationPaint
│  ├─ AnimationLayers / AnimationStates (list view, State graph view) / Bake
│  └─ Log (events, bake results)
└─ StatusBar
```

## 6. Interaction state diagram (main task: key a pose and play)

Playback state (session, ANI `AnimPlayback`): `Stopped` → (Play, `cmd:anim.play` with host `now`) `Playing` ↔ (Pause, `cmd:anim.pause`) `Paused` → (Stop, `cmd:anim.stop`) `Stopped`. Scrubbing (`cmd:anim.seek`) is allowed in `Stopped` and `Paused` only; while `Playing` the playhead follows the host ticks (ADR-0657).

Keying (main document task): `Idle` → (Key pose pressed) `Keying` (`cmd:anim.key_pose` with the session pose at the playhead; one command) → `Idle`. Dragging a key: `Idle` → `Dragging` (preview of key time or value, no command) → release → one `cmd:key.move` or `cmd:key.set_value` → `Idle`. Escape during drag restores the key with no command.

### 6.1 Playback at the clip end and across loops

The clip end, the playhead wrap, the events across a wrap, the late-tick cap and the loop modes are ANI's rules: `animation/time.md` section 5.3 (ADR-0668), section 5.2 (event firing) and section 2 (loop modes, ADR-0661). This workspace restates none of them. Play, Stop and Seek issue the ANI commands, and the viewport shows the playhead and state that ANI returns.

**Late ticks.** The late-tick rule is `animation/time.md` section 5.3, cited here and not restated. The workspace applies no cap of its own.

**Clip replaced while playing.** `Playing` becomes `Stopped` at once (the same effect as `cmd:anim.stop`), the playhead resets to `0`, and no event fires for the replacement.

## 7. Operations

### 7.1 Playhead and playback
- Playhead time is a `TimeUs` (integer microseconds, ADR-0652). The playhead is never in the history.
- Play takes the host's `now` in milliseconds as a payload; a wake is requested 16 ms later (ADR-0657). Events fire on forward crossings only; scrubbing fires nothing. The clip-end stop, the wrap of the playhead and of the clip time, the events across a wrap, the late-tick cap (`MAX_TICK_ADVANCE_MS`), and the refusal of `cmd:anim.play` with a different target while `Playing` or `Paused` (`err:anim.playback_busy`, ADR-0670) are `animation/time.md` section 5.3; this section cites them and states none of them.
- Speed is permille: 1000 is normal; the field accepts 1 to 8000 and clamps.

### 7.2 Keying
- Key pose samples the session pose at the playhead for every bone of the bound skeleton (the pose targets), so one key covers the whole session pose. It commits one `cmd:anim.key_pose` (one entry). Channels already keyed at that time are replaced.
- Insert key at click (Key tool): `cmd:key.insert` at the clicked time and value of the channel row.

### 7.3 Baking
- `cmd:anim.bake` converts drivers to linear keys, optionally reduced (ADR-0659).
- The Bake control's defaults are: time tolerance 0 µs and value tolerance `1e-4` in the channel's unit (metres, radians or the channel's native unit). These defaults are set by this workspace and must be accepted by ANI (`_interfaces.md` §1). The user may change either field; the field rejects a negative value.
- Baking a channel that already holds keys is refused with `err:anim.already_keyed` (`animation/errors.md`), and no command is applied.
- Curve simplify (`cmd:curve.simplify`) runs as a job for curves with more than 256 keys; curves with 256 keys or fewer are simplified inline by the same command with no job.

### 7.4 Left and Right
Left and Right move the playhead to the previous or next key time among the selected channels. When no key exists in that direction, Left moves to `0` and Right moves to `D`, the duration of the edited clip (`duration` of `type:Clip`, ANI, `animation/clip-commands.md`, a `TimeUs` value in microseconds). The toolbar label is "key", and this is the only meaning of the step control.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Play, Pause, Stop | `cmd:anim.play`, `cmd:anim.pause`, `cmd:anim.stop` | none (session) |
| Scrub, step | `cmd:anim.seek`, `cmd:anim.step` | none (session) |
| Speed commit | `cmd:anim.set_speed` | none (session) |
| Key pose | `cmd:anim.key_pose` | one entry |
| Insert key (click) | `cmd:key.insert` | one entry |
| Drag keys (release) | `cmd:key.move` | one entry |
| Value field commit | `cmd:key.set_value` | one entry |
| Tangent mode change | `cmd:key.set_curve` | one entry |
| Delete keys | `cmd:key.delete` | one entry |
| Curve simplify | `cmd:curve.simplify` (job above 256 keys) | one entry |
| Clip loop mode / timing | `cmd:clip.set_timing` | one entry |
| Event add / edit | `cmd:clip.add_event`, `cmd:clip.set_event` | one entry |
| Layer add / set / remove / reorder | `cmd:anim.layer_add`, `cmd:anim.layer_set`, `cmd:anim.layer_remove`, `cmd:anim.layer_reorder` | one entry each |
| Bind asset | `cmd:anim.bind` | one entry |
| Bake | `cmd:anim.bake` | one entry |
| State or transition edit | `cmd:animstate.set_state`, `cmd:animstate.set_transition` (ANI owner; the other `cmd:animstate.*` commands follow the same rule) | one entry each |
| Parameter slider at runtime | `cmd:animstate.set_param` | none (session) |

## 9. Focus and keyboard

- Space plays and pauses; Home and End seek to the clip start and end; Left and Right move to the previous or next key time (section 7.4).
- K inserts a key at the playhead for the selected channel (`cmd:key.insert`).
- Delete removes selected keys (`cmd:key.delete`).
- Ctrl+D (native profile) duplicates the selected keys with a time offset of one frame (the frame of the clip's sampling rate, ANI), as the Alt-drag copies of section 5 (`cmd:key.insert` for each copy). The `browser` profile binds no chord to this action, because `Mod+D` is reserved there (platforms/browser-host.md section 9.1); the browser duplicates keys by Alt-drag on the timeline (index.md section 18, AC-UI-656.2).
- Tab order: transport, timeline rows, curve view, properties fields.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights, with the floor rule of section 3 (1366×768 applies step 3).

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The animation states and diagnostics group of the right dock becomes a 24-point rail at the window's right edge. The asset browser group stays in the left dock.
- `H` minimal (640 to 719) or the viewport floor (section 3): step 3. The timeline and curves group is 120 high; the playhead and transport stay in the tool-options bar.
- `1366×768`: step 3 by the floor rule only. Rectangles are in section 2.

## 11. Native and browser

Identical. Playback uses host ticks in both hosts: native from the event loop, browser from `requestAnimationFrame` converted to milliseconds. Playback never depends on wall time for results: a replay of the same ticks gives the same pose (ADR-0602 and ADR-0657).

## 12. End-to-end walkthrough (creature walking, steps 1 to 5)

1. The user activates the workspace (`cmd:workspace.activate`) and selects the creature asset; if it has no binding the Bind button runs `cmd:anim.bind`.
2. The user poses the legs in the rig workspace's session pose (pose state is shared) and returns here.
3. At time 0 the user presses Key pose: `cmd:anim.key_pose` (one entry). At 500000 µs the user poses the opposite stance and keys again.
4. The user presses Play: `cmd:anim.play`; the viewport plays; the playhead moves in µs; at the end of a `Loop` clip the playhead wraps and the events fire once per cycle as `animation/time.md` section 5.2 states. Stop is `cmd:anim.stop`.
5. The user bakes the legs' gait driver if needed: `cmd:anim.bake`.

## 13. Requirements and acceptance criteria

### REQ-UI-710 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-710.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)]), fixture("animation workspace default arrangement")].
do := [open_workspace("animation")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => region_rects(S) == section_2_rects("animation", S))].
```

#### AC-UI-710.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/animation.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("animation", Size)].
golden := stored_golden_image(workspace("animation"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_region_rects("animation", S) == section_2_rects("animation", S))].
```

### REQ-UI-711 — Playback and scrubbing never touch the history

- **Statement:** Play, pause, stop, seek, step and speed change session state only.
- **Priority:** must

#### AC-UI-711.1 — No history

- **Criterion:** After 100 of these controls, the history head and the document canonical encoding are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("animation workspace with a clip"), generated(100, playback_control(Control))].
do := [apply_each(Control)].
expect := [history_head_after == history_head_before, document_canonical_encoding_after == document_canonical_encoding_before].
```

### REQ-UI-712 — Playhead is integer microseconds

- **Statement:** The playhead is a `TimeUs` value and advances by integer arithmetic.
- **Priority:** must

#### AC-UI-712.1 — Integer advance

- **Criterion:** Playing 1000 ticks of 16 ms at speed 1000 yields a playhead of exactly 16000000 µs; at speed 500 it yields exactly 8000000 µs.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(1000 * time.tick_delta(time.tick_dms(16, 0), 1000) == 16000000 and 1000 * time.tick_delta(time.tick_dms(16, 0), 500) == 8000000).
evidence := concrete.
```

### REQ-UI-713 — One key-pose command per press

- **Statement:** Key pose emits exactly one `cmd:anim.key_pose` per press, with the full set of channel values sampled at the playhead.
- **Priority:** must

#### AC-UI-713.1 — One entry

- **Criterion:** One press with 40 channels emits one command with 40 entries and one history entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("clip with 40 animated channels")].
do := [press("cmd:anim.key_pose")].
expect := [key_pose_commands == 1, entries_in_key_pose_command == 40, history_entries_added == 1].
```

### REQ-UI-714 — Key drag emits one move

- **Statement:** Dragging keys emits no command until release, then exactly one `cmd:key.move` for the selected keys.
- **Priority:** must

#### AC-UI-714.1 — Move

- **Criterion:** A drag of 50 moves emits 0 commands before release and 1 on release; Escape during the drag emits none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("keys selected on the timeline")].
do := [drag_keys(moves(50)), release(), drag_keys(moves(50)), key("Escape")].
expect := [commands_before_release == 0, commands_on_release == 1, commands_after_escape == 0].
```

### REQ-UI-715 — Baking refuses keyed channels

- **Statement:** `cmd:anim.bake` on a channel that holds keys is refused with `err:anim.already_keyed` and no command is applied.
- **Priority:** must

#### AC-UI-715.1 — Refusal

- **Criterion:** Baking a keyed channel shows `err:anim.already_keyed` and the history head is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("keyed channel")].
do := [cmd:anim.bake(channel_of_fixture())].
expect := [bake_result == Err("anim.already_keyed"), inline_error_code == "anim.already_keyed", history_head_after == history_head_before].
```

### REQ-UI-716 — Events fire on forward crossings only

- **Statement:** During playback, an event fires when the playhead crosses its time forward, once per loop cycle for `Loop` clips; scrubbing and stepping fire nothing.
- **Priority:** must

#### AC-UI-716.1 — Crossing rule

- **Criterion:** An event at 500000 µs fires exactly once when playing across it, and zero times when scrubbing across it, as reported by `qry:anim.events`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("event at 500000 us")].
do := [play_across(500000), scrub_across(500000)].
expect := [fired_count_during_play(qry:anim.events) == 1, fired_count_during_scrub(qry:anim.events) == 0].
```

#### AC-UI-716.2 — Wrap in Loop

- **Criterion:** For a `Loop` clip of 1000000 µs with an event at 0, playing from 900000 µs to 1100000 µs in one tick fires the event once at 1000000 µs; playing one tick of 3 s over a `PingPong` clip fires its event at 0 once per forward pass and never on the reverse pass.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(time.moments_loop(0, 1000000, 900000, 1100000) == [1000000])
    & all(C, time.pingpong_tick_case,
        holds(array.all(time.moments_pingpong(0, duration(C), start(C), start(C) + 3000000), M => M rem (2 * duration(C)) == 0)
              and array.len(time.moments_pingpong(0, duration(C), start(C), start(C) + 3000000))
                  == (start(C) + 3000000) / (2 * duration(C)) - start(C) / (2 * duration(C)))).
evidence := [concrete, universal].
```

#### AC-UI-716.3 — Late tick

- **Criterion:** A tick 250 ms late at speed 1000 advances the playhead by exactly 250000 µs more than a punctual tick, the playhead never exceeds `MAX_PLAYHEAD_US`, and a `Once` clip holds at its duration with the state `Stopped`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(time.tick_delta(time.tick_dms(266, 0), 1000) == time.tick_delta(time.tick_dms(16, 0), 1000) + 250000)
    & all(C, time.tick_end_case,
        holds(playhead(time.tick_end(is_once(C), false, duration(C), p1(C), finished(C))) =< limit.max_playhead_us)
        & (holds(is_once(C) and p1(C) >= duration(C))
             => holds(time.tick_end(is_once(C), false, duration(C), p1(C), finished(C)) == AnimTickEnd(duration(C), Stopped(), true)))).
evidence := [concrete, universal].
```

#### AC-UI-716.4 — Clip replaced while playing

- **Criterion:** Replacing the clip during playback sets the state to `Stopped`, the playhead to `0`, and emits no event.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("playing clip"), fixture("replacement clip")].
do := [play(), replace_clip(replacement_clip())].
expect := [playback_state == Stopped(), playhead == 0, events_emitted == 0].
```

### REQ-UI-717 — Tangent modes are inert unless used by Bezier

- **Statement:** Changing a key's tangent mode to Auto, Flat or Linear stores no handle values (ADR-0655).
- **Priority:** must

#### AC-UI-717.1 — No handles stored

- **Criterion:** After setting Auto on a key, the stored key contains no handle values (canonical encoding equal to the encoding of the same key with the mode set and no handles).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, anim.key, holds(canonical_encoding(set_tangent_mode(K, Auto())) == canonical_encoding(key_with_mode_and_no_handles(K, Auto())))).
evidence := universal.
```

### REQ-UI-718 — Keyboard reach of the timeline

- **Statement:** Transport, stepping, key insertion, deletion and duplication are reachable by keyboard.
- **Priority:** must

#### AC-UI-718.1 — Keyboard only

- **Criterion:** On the native profile, a keyboard-only script plays, pauses, inserts a key, deletes it and duplicates a key (Ctrl+D) with zero pointer events. On the `browser` profile the same script runs without the duplicate step, which is a pointer action there (section 9).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profile("native"), profile("browser"), fixture("animation workspace with a clip")].
do := [script("native", [key("Space"), key("Space"), key("K"), key("Delete"), key("Ctrl+D")]), script("browser", [key("Space"), key("Space"), key("K"), key("Delete")])].
expect := [pointer_events("native") == 0, commands_issued("native") == ["cmd:anim.play", "cmd:anim.pause", "cmd:key.insert", "cmd:key.delete", "cmd:key.insert"], commands_issued("browser") == ["cmd:anim.play", "cmd:anim.pause", "cmd:key.insert", "cmd:key.delete"], duplicate_action("browser") == "pointer"].
```

#### AC-UI-718.2 — Left and Right

- **Criterion:** With keys at 100000 and 300000 µs on the selected channel and the playhead at 200000 µs, Right moves the playhead to 300000 µs and Left moves it to 100000 µs; with the playhead at 300000 µs and the edited clip of duration 400000 µs (so `D` = 400000), Right moves it to `D`, which is 400000 µs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("keys on the selected channel at 100000 and 300000"), clip_duration(400000)].
do := [set_playhead(200000), key("Right"), key("Left"), set_playhead(300000), key("Right")].
expect := [playhead_after_first_right == 300000, playhead_after_left == 100000, playhead_after_second_right == 400000].
```

### REQ-UI-719 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-719.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [open_workspace("animation")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

### REQ-UI-910 — Added tabs change no rectangle

- **Statement:** The tabs `ui:panel.anim_audio`, `ui:panel.anim_timelapse`, `ui:panel.anim_motion_paths`, `ui:panel.anim_paint` and `ui:panel.anim_bake` are tabs of existing groups of `preset(animation)`; the rectangles of section 2 hold at all three sizes with each of them active.
- **Priority:** must

#### AC-UI-910.1 — Rectangles with each tab active

- **Criterion:** Activating each of the 5 tabs in turn at 1920×1080, 1366×768 and 1024×640 leaves all 6 regions of section 2 equal to the table with tolerance 0 points.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("animation")].
do := [open_workspace("ws.animation"), activate_tab("ui:panel.anim_audio"), activate_tab("ui:panel.anim_timelapse"), activate_tab("ui:panel.anim_motion_paths"), activate_tab("ui:panel.anim_paint"), activate_tab("ui:panel.anim_bake")].
expect := [region_rects_after_each_tab == section_2_rects("ws.animation", Size)].
```

### REQ-UI-911 — Switching timeline views keeps time, selection and playback

- **Statement:** Switching between the Frames view and the Dope sheet view of the timeline is a session value; it keeps the playhead, the selected keys and cels, the zoom of the time axis and the playback state, and sends no command.
- **Priority:** must

#### AC-UI-911.1 — View switch

- **Criterion:** After 50 switches while playing, the playhead time in microseconds advances only by the playback ticks, the selection set is identical, and the history head and canonical encoding are unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("animation workspace with a clip of 24 frames and 6 selected keys"), playing(true)].
do := [switch_timeline_view_times(50)].
expect := [selection_after == selection_before, history_head_after == history_head_before, canonical_encoding_after == canonical_encoding_before, playhead_us_after >= playhead_us_before].
```

### REQ-UI-912 — Gestures on lanes, paths and states are one command each

- **Statement:** A key, event, marker, audio-clip or state-graph gesture sends one command on release; the previews in between are session state; Escape sends nothing.
- **Priority:** must

#### AC-UI-912.1 — One entry per gesture

- **Criterion:** An audio clip drag of 60 frames adds exactly 1 history entry and a cancelled drag adds 0.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("animation workspace with one audio track clip")].
do := [drag_audio_clip(frames(60)), release(), begin_audio_clip_drag(), key("Escape")].
expect := [history_entries_added == 1].
```

## 14. Errors

`err:anim.already_keyed` and ANI command errors (`err:anim.*`, `err:animstate.*`, `err:clip.*`) are shown inline on the field or row that raised them. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Playback state and playhead time are announced when playback starts and stops, not per tick.
- Keyboard-only use is complete (REQ-UI-718).
- Reduced motion removes the playhead glide; the playhead jumps to its position each tick.

## 16. Test identifiers

### TEST-UI-910 — Added tabs keep the rectangles

- **Verifies:** AC-UI-910.1
- **Method:** ui-interaction

### TEST-UI-911 — Timeline view switch

- **Verifies:** AC-UI-911.1
- **Method:** ui-interaction

### TEST-UI-912 — Lane gesture commands

- **Verifies:** AC-UI-912.1
- **Method:** ui-interaction

### TEST-UI-710 — Layout, keyboard reach and floors

- **Verifies:** AC-UI-710.1, AC-UI-718.1, AC-UI-718.2, AC-UI-719.1
- **Method:** ui-interaction

### TEST-UI-711 — Session, keying, baking and events

- **Verifies:** AC-UI-711.1, AC-UI-713.1, AC-UI-714.1, AC-UI-715.1, AC-UI-716.1, AC-UI-716.4
- **Method:** integration

### TEST-UI-712 — Integer playhead, loop wrap, late ticks and tangent storage

- **Verifies:** AC-UI-712.1, AC-UI-716.2, AC-UI-716.3, AC-UI-717.1
- **Method:** unit

### TEST-UI-713 — Golden screenshots at three sizes

- **Verifies:** AC-UI-710.2
- **Method:** golden-image
