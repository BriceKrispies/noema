# ui:ws.skeletal_rigging — Skeletal rigging workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-700..709. Mockup: [../mockups/skeletal-rigging.svg](../mockups/skeletal-rigging.svg).

## 1. Purpose

Build and check the articulation of an asset: generate or edit the skeleton, set the bind pose, define joint limits, IK chains and targets, foot contacts and sockets, weight the skin, and pose the rig to test it. Rigging is structure first: a rest-pose edit is a document change, and a pose test is a session change that becomes stored only through an explicit key (`anim.key_pose`, owned by the animation workspace).

## 2. Default panel arrangement

The default tree of this workspace is `preset(skeletal_rigging)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `H[a=300, b=*]`, `V[a=560, b=*]`, holding the group `ui:panel.skeleton`, `ui:panel.document_hierarchy` above the group `ui:panel.ik_targets`, `ui:panel.joint_constraints`, `ui:panel.anim_constraints` (the last is the bone constraint list of ADR-1306); the centre column `V[a=*, b=180]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.log`; and the right dock `H[a=*, b=340]`, `V[a=340, b=*]`, holding the group `ui:panel.properties`, `ui:panel.transform` above the group `ui:panel.skin_weights`, `ui:panel.anim_weight_paint`, `ui:panel.anim_mesh`, `ui:panel.anim_outfits` (weights list, brush, sprite mesh, slots and skin sets). The mesh, weight and outfit tasks of ADR-1509 are modes and tabs of this workspace ([skeletal-rigging-mesh-weights.md](skeletal-rigging-mesh-weights.md)); the added tabs change no rectangle, because tabs share their group. The timeline for pose testing is opened as the dope sheet view (`ui:control.timeline.dopesheet_view`) in the shared timeline dock when the user adds keys, not as a group of this tree. Mockup: [../mockups/skeletal-rigging.svg](../mockups/skeletal-rigging.svg).

Primary panel: `ui:panel.viewport`. The Diagnostics view is `ui:panel.log`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(skeletal_rigging)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Skeleton hierarchy and document hierarchy | 40, 56, 300, 560 | 40, 56, 300, 560 | 64, 56, 200, 560 |
| IK targets and joint constraints | 40, 621, 300, 435 | 40, 621, 300, 123 | rail: 40, 56, 24, 560 |
| DOC group | 345, 56, 1230, 815 | 345, 56, 676, 503 | 269, 56, 526, 435 |
| Viewport | 345, 80, 1230, 791 | 345, 80, 676, 479 | 269, 80, 526, 411 |
| Diagnostics and log | 345, 876, 1230, 180 | 345, 564, 676, 180 | 269, 496, 526, 120 |
| Properties and transform inspector | 1580, 56, 340, 340 | 1026, 56, 340, 340 | 800, 56, 200, 560 |
| Skin weights | 1580, 401, 340, 655 | 1026, 401, 340, 343 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 300 − 340 = 1230`; DOC height `995 − 180 = 815`; left groups 560 and `995 − 560 = 435`; right groups 340 and `995 − 340 = 655`.
- 1366×768: no collapse step. Centre width `1316 − 640 = 676`; DOC height `683 − 180 = 503`; left groups 560 and `683 − 560 = 123`; right groups 340 and `683 − 340 = 343`. No clamp applies (560 is below the 563 limit).
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `984 − 24 − 200 − 5 − 5 − 200 − 24 = 526`; DOC height `560 − 120 − 5 = 435`. Splitters: x 264 to 269, x 795 to 800, y 491 to 496. The viewport is 526 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Mode (Rest edit, Pose test), Add bone (`cmd:bone.create`), Auto rig (`cmd:rig.generate_skeleton`, enabled when the asset has a mesh and no skeleton), Set bind pose (`cmd:rig.set_bind_pose`), Keep skin fixed toggle (payload flag `keep_skin_fixed` of `cmd:bone.update`, the rest-edit command of a skinned skeleton, section 6.1; ADR-0554, ADR-0564), Weight paint toggle, Mirror symmetry toggle, Reset pose (`cmd:pose.reset`), Validate (`qry:rig.validate`).
- **Tool strip:** Select, Bone move (rest edit), FK rotate (pose test), IK drag (pose test), Weight brush (weight paint), Pan, Zoom.
- **Status bar:** bones, chains, contacts, sockets counts; validation result; mode.

## 4. Task-specific tools

- **Joint limits editor** (`ui:panel.joint_constraints`): per bone, hinge or ball type, limits in degrees for hinge; swing half-angles `swing_y`, `swing_z` and twist interval for ball (ADR-0552, each at most 1.5 radians in the stored value; the field converts degrees with the rule `rad = deg × π / 180` in the boundary).
- **IK editor** (`ui:panel.ik_targets`): chain list, solver (TwoBone or Fabrik, ADR-0551), target bone, pole target, enabled flag, foot contact list.
- **Weight painting:** brush radius, strength and mode (add, subtract, smooth, normalise). The stroke is recorded as one `cmd:skin.set_weights` on release; influences are capped at four per vertex (ADR-0558).

## 5. Components

```
SkeletalRiggingWorkspace
├─ ToolOptionsBar: Mode, AddBone, AutoRig, SetBindPose, KeepSkinFixed, WeightPaint, Mirror, ResetPose, Validate
├─ ToolStrip (rest, pose, weight tools)
├─ DockArea
│  ├─ SkeletonHierarchy (bone tree) / DocumentHierarchy
│  ├─ IkTargets (chains, targets) / JointConstraints (limits) / BoneConstraints (list)
│  ├─ Viewport (bones, joints, IK targets, weights colour overlay)
│  ├─ Log (diagnostics with location)
│  ├─ Jobs (ui:panel.jobs)
│  ├─ Properties / TransformInspector (bone head, tail, roll, rest transform)
│  └─ SkinWeights (per-vertex list, influence table) / WeightPaint (brush, bones, lock) / SpriteMesh / SlotsAndSkinSets
└─ StatusBar
```

## 6. Interaction state diagram

Rest edit (main task: move a bone head): `Idle` → (drag head handle) `Dragging` (preview of the rest transform, no command) → (release) `Committed` (`cmd:bone.update` with the head field, which carries `keep_skin_fixed` on a skinned skeleton) → `Idle`. The release is subject to the Keep skin fixed rule of section 6.1 when the asset is skinned.

Pose test (main task: drag an IK target): `Idle` → (drag target) `Solving` (session pose updated on every move by the RIG evaluation, no command) → (release) `Held` (the session pose keeps the solved values) → `Idle`. Escape during `Solving` restores the pose from before the drag. The pose is never stored by release: storing needs `anim.key_pose` in the animation workspace.

### 6.1 Keep skin fixed (rest changes of a skinned asset)

Every command that changes the rest transform of a bone of a skinned skeleton is subject to one pre-check: `cmd:bone.update` when it changes head, tail or roll, and `cmd:node.set_transform` when it moves a bone head or tail. The rest edit that keeps the mesh still is `cmd:bone.update` with `keep_skin_fixed = true`, because `cmd:node.set_transform` has no such field. The rule is ADR-0554: the bind world transforms of the skin are kept.

- **Keep skin fixed off:** the pre-check refuses the change with `err:bone.skin_rebind_required`, the RIG code that the pre-check mirrors. No command is built. The refusal shows inline in the Properties panel (or on the viewport handle that was dragged), as a row with a toggle labelled Keep skin fixed. The toggle is the same control as the tool-options bar toggle.
- **Keep skin fixed on:** the command is sent with `keep_skin_fixed = true` in its payload. The skin's stored bind pose is kept, and the inverse bind transforms derived from it are unchanged (ADR-0554). Only the rest geometry of the bone changes.
- Commands that do not change rest transforms are not gated: joint limits and the bone name (`cmd:bone.update` with limit or name fields), IK settings, sockets and contacts.

Bind pose change (Set bind pose): `cmd:rig.set_bind_pose` has no keep-skin-fixed field and RIG refuses it on a skinned skeleton with `err:bone.skin_rebind_required` whatever the toggle says (`rigging/commands.md`, ADR-0564). The control is therefore disabled on a skinned asset, with that reason shown inline. The toggle applies to rest edits only.

## 7. Operations

### 7.1 Pose test and session pose
- `cmd:pose.set_bone` and `cmd:pose.set_ik_target` change the session pose (not undoable), evaluated by `qry:rig.evaluate`. Each call carries the rotation as a unit quaternion and the translation of the target, validated by the RIG owner.
- Limits: a joint rotation that exceeds its limits is clamped by RIG; the viewport draws the clamped value, and the properties panel shows "clamped" in the field's status.
- `cmd:pose.reset` returns the session pose to the bind pose and needs no confirmation.

### 7.2 Weight painting
- The stroke collects vertices within the brush radius in a session buffer; on release one `cmd:skin.set_weights` is issued with the new weights for the touched vertices, normalised by RIG's rule (ADR-0558).
- Auto weights: `cmd:skin.auto_weights` runs as a job for the whole asset (ADR-0553 rule, geodesic falloff), with the job shown in the Jobs panel (`ui:panel.jobs`).

### 7.3 Skeleton generation and sockets
- `cmd:rig.generate_skeleton` takes its mesh source and options, including the joint count 2 to 64 (ADR-0559). It refuses with `err:rig.skeleton_exists` when the asset already has a skeleton; it never replaces one.
- Sockets: `cmd:socket.create`, `cmd:socket.update`, `cmd:socket.remove`, from the Sockets section of the Properties panel.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Add bone button or click with Add mode | `cmd:bone.create` | one entry |
| Rest bone field commit (head, tail, roll) | `cmd:bone.update`, subject to section 6.1 | one entry |
| Bone-head drag release | `cmd:bone.update` (head field), subject to section 6.1 | one entry |
| Bone delete | `cmd:bone.remove` | one entry (reference policy of DATA applies) (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Auto rig | `cmd:rig.generate_skeleton` | one entry |
| Set bind pose | `cmd:rig.set_bind_pose` (disabled on a skinned asset, section 6.1) | one entry |
| FK rotate release | `cmd:pose.set_bone` | none (session pose) |
| IK drag | `cmd:pose.set_ik_target` (per move, session) | none |
| Reset pose | `cmd:pose.reset` | none |
| Chain add / update / remove | `cmd:ik.chain_create`, `cmd:ik.chain_update`, `cmd:ik.chain_remove` | one entry each |
| Foot contact set / remove | `cmd:ik.contact_set`, `cmd:ik.contact_remove` | one entry each |
| Joint limit commit | `cmd:bone.update` (limit fields of the bone) | one entry |
| Weight stroke release | `cmd:skin.set_weights` | one entry |
| Auto weights | `cmd:skin.auto_weights` (job) | one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Socket add / edit / remove | `cmd:socket.create`, `cmd:socket.update`, `cmd:socket.remove` | one entry each |
| Validate | `qry:rig.validate` | not applicable |

## 9. Focus and keyboard

- Opening the workspace focuses the viewport. M switches Mode between Rest edit and Pose test; W switches to Weight paint.
- In Pose test, arrow keys with an IK target selected move the target by one grid step; each key press is one session update (`cmd:pose.set_ik_target`, session, no undo).
- Bracket keys change the weight brush radius by one step.
- Enter in the hierarchy renames the selected bone (`cmd:bone.update`, name field).
- Tab moves through the Properties fields in order: name, head, tail, roll, limit type, limit values, then the Keep skin fixed row when it is shown.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The IK and joint constraints group of the left dock and the skin weights group of the right dock become 24-point rails at the window edges.
- `H` minimal (640 to 719): step 3. The diagnostics and log group is 120 high; validation result stays in the status bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical behaviour. Auto weights and auto rig run on the job pools (ADR-0908 in the browser). Weight colour overlays use the GPU path, whose output equals canonical output bit for bit (ADR-0016); the canonical CPU path is used only where a GPU capability is missing (ADR-0416).

## 12. End-to-end walkthrough (creature rigging, steps 1 to 5)

1. The user activates the workspace (`cmd:workspace.activate`) and selects the creature asset.
2. The user presses Auto rig: `cmd:rig.generate_skeleton` produces the bone tree, joint limits and IK chains from the grammar output (ADR-0282).
3. The user switches to Pose test and drags the front-left foot target: `cmd:pose.set_ik_target` updates the session pose on each move; the leg solves with clamped limits.
4. The user switches to Weight paint, runs Auto weights (job), and paints a 4-vertex correction on the shoulder: `cmd:skin.set_weights` on release.
5. Validate returns zero errors; the status bar shows "valid".

## 13. Requirements and acceptance criteria

### REQ-UI-700 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-700.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("skeletal_rigging")].
do := [open_workspace("ws.skeletal_rigging")].
expect := [region_rect("skeleton_hierarchy_and_document_hierarchy", 1920, 1080) == rect(40, 56, 300, 560), region_rect("skeleton_hierarchy_and_document_hierarchy", 1366, 768) == rect(40, 56, 300, 560), region_rect("skeleton_hierarchy_and_document_hierarchy", 1024, 640) == rect(64, 56, 200, 560), region_rect("ik_targets_and_joint_constraints", 1920, 1080) == rect(40, 621, 300, 435), region_rect("ik_targets_and_joint_constraints", 1366, 768) == rect(40, 621, 300, 123), region_rect("ik_targets_and_joint_constraints", 1024, 640) == rect(40, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(345, 56, 1230, 815), region_rect("doc_group", 1366, 768) == rect(345, 56, 676, 503), region_rect("doc_group", 1024, 640) == rect(269, 56, 526, 435), region_rect("viewport", 1920, 1080) == rect(345, 80, 1230, 791), region_rect("viewport", 1366, 768) == rect(345, 80, 676, 479), region_rect("viewport", 1024, 640) == rect(269, 80, 526, 411), region_rect("diagnostics_and_log", 1920, 1080) == rect(345, 876, 1230, 180), region_rect("diagnostics_and_log", 1366, 768) == rect(345, 564, 676, 180), region_rect("diagnostics_and_log", 1024, 640) == rect(269, 496, 526, 120), region_rect("properties_and_transform_inspector", 1920, 1080) == rect(1580, 56, 340, 340), region_rect("properties_and_transform_inspector", 1366, 768) == rect(1026, 56, 340, 340), region_rect("properties_and_transform_inspector", 1024, 640) == rect(800, 56, 200, 560), region_rect("skin_weights", 1920, 1080) == rect(1580, 401, 340, 655), region_rect("skin_weights", 1366, 768) == rect(1026, 401, 340, 343), region_rect("skin_weights", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-700.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/skeletal-rigging.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("skeletal_rigging", Size)].
golden := stored_golden_image(workspace("skeletal_rigging"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.skeletal_rigging", Size)].
```

### REQ-UI-701 — Pose edits are session-only

- **Statement:** Pose test edits change the session pose only; they never change the document revision.
- **Priority:** must

#### AC-UI-701.1 — No revision

- **Criterion:** After 200 IK target moves and 50 FK rotations, the history head and the document canonical encoding are unchanged; `qry:rig.evaluate` reflects the moved pose.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.skeletal_rigging"), pose_test_mode(), history_head_before(), canonical_encoding_before()].
do := [move_ik_target(200), rotate_fk(50)].
expect := [history_head_after == history_head_before, canonical_encoding_after == canonical_encoding_before, qry:rig.evaluate() == session_pose_after_moves].
```

### REQ-UI-702 — Skinned rest change requires Keep skin fixed

- **Statement:** A rest change of a bone of a skinned asset, from any path of section 6.1, is refused unless Keep skin fixed is set, in which case `keep_skin_fixed = true` is passed in the `cmd:bone.update` payload and the bind world transforms are kept. A bind pose change on a skinned asset is refused by RIG whatever the toggle says.
- **Priority:** must

#### AC-UI-702.1 — Refusal and acceptance (bind pose)

- **Criterion:** On a skinned asset the Set bind pose control is disabled and shows `err:bone.skin_rebind_required` inline; with the Keep skin fixed toggle on or off it emits 0 commands.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, bool,
        holds(ws.skeletal.bind_pose_control_enabled(Skinned(K)) == false
              and ws.skeletal.bind_pose_error(Skinned(K)) == Err("bone.skin_rebind_required")
              and ws.skeletal.bind_pose_commands(Skinned(K)) == 0)).
evidence := exhaustive.
```

#### AC-UI-702.2 — Refusal and acceptance (rest edit paths)

- **Criterion:** For each of `cmd:bone.update` (head, tail, roll fields), and a bone-head drag (released as `cmd:bone.update` with the head field), on a skinned asset with the flag off: 0 commands and `err:bone.skin_rebind_required` shown. With the flag on: one command carrying `keep_skin_fixed = true`, and the skin's inverse bind transforms are byte-equal before and after.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.skeletal_rigging"), skinned_asset(), paths(["bone.update.head", "bone.update.tail", "bone.update.roll", "bone_head_drag_release"])].
do := [edit_rest("bone.update.head", false), edit_rest("bone.update.tail", false), edit_rest("bone.update.roll", false), edit_rest("bone_head_drag_release", false), edit_rest("bone.update.head", true), edit_rest("bone.update.tail", true), edit_rest("bone.update.roll", true), edit_rest("bone_head_drag_release", true)].
expect := [commands_when_flag_off == 0, paths_showing_error_when_flag_off == 4, commands_when_flag_on == 4, all_commands_carry_keep_skin_fixed_true == true, inverse_bind_transforms_after == inverse_bind_transforms_before].
```

#### AC-UI-702.3 — Ungated fields

- **Criterion:** A joint-limit change and a bone rename on a skinned asset with the flag off each emit exactly one command and show no refusal.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.skeletal.change_commands(LimitChange(), Skinned(false)) == 1
        and ws.skeletal.change_commands(BoneRename(), Skinned(false)) == 1
        and ws.skeletal.change_refusal(LimitChange(), Skinned(false)) == None()
        and ws.skeletal.change_refusal(BoneRename(), Skinned(false)) == None()).
evidence := concrete.
```

### REQ-UI-703 — Joint limit values are bounded

- **Statement:** A ball joint's swing half-angle entered in degrees is converted to radians and refused when it exceeds 1.5 radians (ADR-0552).
- **Priority:** must

#### AC-UI-703.1 — Bound

- **Criterion:** Entering 85.94 degrees (1.499936 rad) commits; entering 85.95 degrees (1.500110 rad) emits 0 commands and shows the bound in the field.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(ws.skeletal.swing_field_commands(85.94) == 1
        and ws.skeletal.swing_field_commands(85.95) == 0
        and ws.skeletal.swing_field_bound_shown(85.95) == 1.5).
evidence := concrete.
```

### REQ-UI-704 — Weight strokes produce one command

- **Statement:** A weight-paint stroke emits one `cmd:skin.set_weights` on release and none before.
- **Priority:** must

#### AC-UI-704.1 — One command

- **Criterion:** A scripted stroke over 300 moves emits 0 commands before release and 1 on release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.skeletal_rigging"), weight_paint_mode()].
do := [stroke(300), release()].
expect := [commands_before_release == 0, commands_on_release == 1].
```

### REQ-UI-705 — At most four influences in the UI

- **Statement:** The weight editor never shows more than four influences per vertex and normalises the shown values to sum to 1.
- **Priority:** must

#### AC-UI-705.1 — Influence cap

- **Criterion:** For a vertex with 6 bones weighted, the SkinWeights panel lists the four largest, and their values sum to 1 within 1e-9.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(V, ws.skeletal.six_bone_vertex,
        holds(array.len(ws.skeletal.listed_bones(V)) == 4
              and array.all(ws.skeletal.listed_bones(V), B => array.all(ws.skeletal.unlisted_bones(V), U => ws.skeletal.weight(V, B) >= ws.skeletal.weight(V, U)))
              and f64.abs(ws.skeletal.shown_sum(V) - 1.0) =< 1.0e-9)).
evidence := universal.
```

### REQ-UI-706 — Escape restores the session pose

- **Statement:** Escape during an IK drag restores the pose from before the drag.
- **Priority:** must

#### AC-UI-706.1 — Restore

- **Criterion:** After a drag of 100 moves and Escape, the session pose equals the pre-drag pose bit for bit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.skeletal_rigging"), ik_target_selected(), session_pose_before_drag()].
do := [drag_ik_target(100), key("Escape")].
expect := [bit_equal(session_pose_after, session_pose_before) == true].
```

### REQ-UI-707 — Clamped joints are shown

- **Statement:** A joint value clamped by its limit is shown with a clamped marker in the Properties panel.
- **Priority:** must

#### AC-UI-707.1 — Marker

- **Criterion:** Driving a hinge beyond its limit shows the clamped marker on that joint and the value equals the limit bound.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.skeletal_rigging"), hinge_bone_with_limit()].
do := [drive_hinge_beyond_limit()].
expect := [clamped_marker_shown(hinge) == true, joint_value == limit_bound].
```

### REQ-UI-708 — Keyboard reach

- **Statement:** Every bone, chain and weight operation is reachable from the keyboard.
- **Priority:** must

#### AC-UI-708.1 — Keyboard only

- **Criterion:** A keyboard-only script adds a bone, sets its limit and resets the pose with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.skeletal_rigging"), keyboard_only(true)].
do := [add_bone_by_keyboard(), set_limit_by_keyboard(), reset_pose_by_keyboard()].
expect := [pointer_events == 0, bone_added == true, limit_set == true, pose_reset == true].
```

### REQ-UI-709 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-709.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.skeletal_rigging")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

### REQ-UI-930 — Tabs added to a group change no rectangle

- **Statement:** The tabs `ui:panel.anim_constraints`, `ui:panel.anim_weight_paint`, `ui:panel.anim_mesh` and `ui:panel.anim_outfits` are tabs of existing groups of `preset(skeletal_rigging)`; the rectangles of section 2 hold at all three sizes with and without those tabs active.
- **Priority:** must

#### AC-UI-930.1 — Rectangles with each tab active

- **Criterion:** Activating each of the four tabs in turn at 1920×1080, 1366×768 and 1024×640 leaves all 7 rectangles of section 2 equal to the table with tolerance 0 points.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("skeletal_rigging")].
do := [open_workspace("ws.skeletal_rigging"), activate_tab("ui:panel.anim_constraints"), activate_tab("ui:panel.anim_weight_paint"), activate_tab("ui:panel.anim_mesh"), activate_tab("ui:panel.anim_outfits")].
expect := [region_rects_after_each_tab == section_2_rects("ws.skeletal_rigging", Size)].
```

### REQ-UI-931 — Mesh and constraint gestures are one command each

- **Statement:** A sprite mesh vertex or edge gesture sends one `cmd:rig.sprite_mesh_edit` on release; Generate mesh sends one `cmd:rig.sprite_mesh_generate`; each constraint field commit sends one command of the constraint family; the previews in between are session state.
- **Priority:** must

#### AC-UI-931.1 — One entry per gesture

- **Criterion:** A vertex drag of 90 frames adds exactly 1 history entry, and a cancelled drag (Escape) adds 0.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("rigging workspace with a sprite mesh of 40 vertices")].
do := [drag_vertex(7, frames(90)), release(), begin_vertex_drag(8), key("Escape")].
expect := [history_entries_added == 1, envelopes_of("cmd:rig.sprite_mesh_edit") == 1].
```

## 14. Errors

`err:bone.skin_rebind_required` (RIG; the pre-check of section 6.1 mirrors it) is shown inline, never in a modal dialog. The RIG and SYN codes of their commands are shown inline on the field that raised them. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- The refusal row of section 6.1 is announced when it appears; its toggle has the name Keep skin fixed and its state.
- Bone and chain selection is announced with the bone name and its parent.
- Keyboard-only use is complete (REQ-UI-708). Reduced motion removes the pose-solve preview easing; the solved value is shown at once.

## 16. Test identifiers

### TEST-UI-700 — Layout, IK restore, clamp marker and keyboard reach

- **Verifies:** AC-UI-700.1, AC-UI-706.1, AC-UI-707.1, AC-UI-708.1, AC-UI-709.1
- **Method:** ui-interaction

### TEST-UI-701 — Session pose and weight stroke commands

- **Verifies:** AC-UI-701.1, AC-UI-704.1
- **Method:** integration

### TEST-UI-702 — Bind pose and rest-edit refusal, limit bound and influence cap

- **Verifies:** AC-UI-702.1, AC-UI-702.2, AC-UI-702.3, AC-UI-703.1, AC-UI-705.1
- **Method:** unit

### TEST-UI-930 — Added tabs keep the rectangles
- **Verifies:** AC-UI-930.1
- **Method:** ui-interaction

### TEST-UI-931 — Mesh gesture commands
- **Verifies:** AC-UI-931.1
- **Method:** ui-interaction

### TEST-UI-703 — Golden screenshots at three sizes

- **Verifies:** AC-UI-700.2
- **Method:** golden-image
