# Joint constraints

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-365 to REQ-UI-369.

## ui:panel.joint_constraints — Joint constraints

Edits the joint limit of the selected bone (RIG `JointLimit`, `rigging/data-structures.md` §3.2): hinge and ball
limits and the swing-twist cone (ADR-0552: elliptical swing cone, half-angles up to 1.5 rad). It also shows the bone's
rest-pose angle read-only, and the range of motion that the viewport overlay draws.

### Layout (px)

```
+-- Joint limits: forearm_R (hinge) ------------------------------------------------------ 24 +
| Kind          [ Hinge v ]  (Hinge | Ball | Fixed | Free)                                    | 24
| Flex min      [ -150.0 ] °     Flex max  [ 0.0 ] °      rest  -20.0 ° (read only)           | 24
| Hinge axis    [ X v ]  (bone-local)                                                          | 24
| -------------------------------------------------------------------------------------------- |
| Range preview   [ arc graphic 160 × 96 px, limits in DS accent, rest marker ]               | 96
| Violations  none  (rest pose within limits)                                                  | 20
+--------------------------------------------------------------------------------------------+
```

Ball form (shown instead of the hinge rows when Kind is Ball), DEF-UI-R1-334:

```
| Kind          [ Ball v ]                                                                    | 24
| Swing a (y)   [ 0.80 ] rad  (0, 1.5]     Swing b (z)  [ 0.50 ] rad  (0, 1.5]                | 24
| Twist min     [ -0.40 ] rad              Twist max    [ 0.40 ] rad   (twist range [-π, π])  | 24
```

- The arc preview is 160 × 96 px; a Ball joint shows the elliptical swing cone of the half-angles `a` (y) and `b` (z)
  instead, with the twist range as a second arc.
- Hinge angles display in degrees with one decimal; Ball fields display in radians with two decimals (the RIG field
  units). Stored values are radians (`contracts.md` §7.1).

### Limit rules (RIG)

- `Hinge { axis, min, max }`: `-π ≤ min ≤ max ≤ π` rad. A hinge limit does not store the rest angle; the rest angle is
  the bone's rest-pose rotation, which the panel shows read-only (below).
- `Ball { swing_y, swing_z, twist_min, twist_max }`: `swing_y`, `swing_z` each in (0, `RIG_SWING_MAX` = 1.5] rad
  (ADR-0552); `twist_min ≤ twist_max`, both in [−π, π].
- `Fixed` and `Free` have no fields. `Free` is the kind named "None" in older drafts: a bone with no limit is `Free`.
  A root bone may use only `Fixed` or `Free` (RIG REQ-RIG-003), so the Kind drop-down offers Hinge and Ball only for a
  bone with a parent.
- A refused limit (`err:bone.joint_invalid`, RIG) shows its line and leaves the bone unchanged.

### Rest angle and violations (DEF-UI-R1-333)

- The rest-pose angle of the hinge is read from `qry:rig.evaluate` (the bone's rest rotation about the hinge axis). The
  panel does not edit it. A rest change is a bind-pose change, made through `cmd:rig.set_bind_pose` in the skeleton
  panel, not through the joint limit.
- A rest angle outside [min, max] is stored (RIG validates the limit and the bind pose separately). It is a warning, not a
  refusal: `qry:rig.validate` returns the warning and the Violations line shows its text. No envelope is sent by the
  panel for it, so the stored state is unchanged by the panel.

### Data source

- `qry:rig.evaluate` for the rest-pose angle; `qry:rig.validate` for violations.
- The live pose angle through `qry:pose.session` for the marker in the preview, when a pose is being edited.
- The bone's current `JointLimit` through `qry:rig.evaluate` (the bone record).

### Controls

Every field commit sends one `cmd:bone.update` `{ document, asset, node, bone, patch: BonePatch, keep_skin_fixed: false }` with
`patch.joint = Some(JointLimit)` built from the bone's current limit with the committed field replaced. Joint limits
do not change the rest geometry, so `keep_skin_fixed` is `false` (RIG `cmd:bone.update` rule for a non-geometric patch).

| Control | Command and patch |
|---|---|
| Kind drop-down | `patch.joint = Some(Hinge { axis, min, max })` (defaults `axis = X`, `min = −π/2`, `max = 0`), or `Some(Ball { ... })` (defaults `swing_y = swing_z = 0.5`, `twist_min = −0.25`, `twist_max = 0.25`), or `Some(Fixed)`, or `Some(Free)` |
| Flex min, Flex max (hinge) | `patch.joint = Some(Hinge { ..., min: v })` or `max: v` |
| Hinge axis | `patch.joint = Some(Hinge { axis: a, ... })` |
| Swing a, Swing b, Twist min, Twist max (ball) | `patch.joint = Some(Ball { ... })` with the one field replaced |
| Rest | read only; no command |
| Preview | view only |

Each committed field is one envelope (`common.md` §4.3). Changing Kind is one envelope.

### Selection

Shows the bone of `selection.items` (`SelectionTarget::Bone`), through `cmd:selection.set` like every object kind. Not
applicable for a root bone with no parent (a root has no joint): the state text says so.

### States

| State | Text |
|---|---|
| Not applicable | "Select a bone with a parent to edit its joint." |
| Root bone | "The root bone has no joint." |
| Violation | Violations line in error colour with the rule's text |
| Loading, error | As `common.md` §2, §8 |

### Context menu

Set kind (Hinge, Ball, Fixed, Free: each one `cmd:bone.update`); Reset limits to rest pose range (`cmd:bone.update` with
the limit of the bone's rest range: hinge `[rest, rest]` is not allowed, so the reset is `[rest − 0.5 rad, rest + 0.5 rad]`
clamped to [−π, π]); Copy limits (local action `CopyText` of the limits as displayed; no command).

### Keyboard

Tab order for a hinge: Kind, Flex min, Flex max, Hinge axis. For a ball: Kind, Swing a, Swing b, Twist min, Twist max.
Up and Down change the focused angle by 1° (Shift 10°); a ball radian field changes by 0.01 rad (Shift 0.1 rad).

### Accessibility

The preview has a text alternative: "Range from −150.0 to 0.0 degrees, rest −20.0" (hinge), or "Swing half-angles 0.80 and
0.50 radians, twist −0.40 to 0.40 radians" (ball).

### Native and browser

Identical.

### REQ-UI-365 — Limit fields by kind
- **Statement:** For Hinge the panel shows flex limits and the hinge axis; for Ball, the swing half-angles and both twist limits; for Fixed and Free, no limit fields.
- **Priority:** must

#### AC-UI-365.1 — Field set per kind
- **Criterion:** For each of the four kinds the visible field set equals the rule above, with zero differences; the Ball form shows Swing a, Swing b, Twist min and Twist max.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [bone_with_parent(), kinds(["Hinge", "Ball", "Fixed", "Free"])].
do := [set_kind("Hinge"), set_kind("Ball"), set_kind("Fixed"), set_kind("Free")].
expect := [visible_fields(Hinge()) == ["Flex min", "Flex max", "Hinge axis"], visible_fields(Ball()) == ["Swing a", "Swing b", "Twist min", "Twist max"], visible_fields(Fixed()) == [], visible_fields(Free()) == [], field_set_differences == 0].
```

### REQ-UI-366 — Swing half-angle range
- **Statement:** The Ball swing half-angle fields accept values in (0, 1.5] rad and show `err:panel.invalid_number` outside that range without sending a command.
- **Priority:** must

#### AC-UI-366.1 — Range enforcement
- **Criterion:** Entering 1.5 rad (85.9°) is accepted; 1.6 rad and 0 are rejected with zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [ball_joint()].
do := [enter_swing(1.5), enter_swing(1.6), enter_swing(0.0)].
expect := [accepted(1.5) == true, envelopes_after(1.6) == 0, envelopes_after(0.0) == 0].
```

### REQ-UI-367 — Rest violation shown as a warning
- **Statement:** The Violations line shows the rule text when the rest angle is outside the hinge limits; the panel sends no command for it.
- **Priority:** must

#### AC-UI-367.1 — Violation text
- **Criterion:** With rest −20° and limits [0°, 90°] the line shows the violation text (from `qry:rig.validate`) and zero other text, and zero envelopes are sent; with rest 45° it shows "none".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [hinge(min_deg(0.0), max_deg(90.0)), rest(-20.0), rest(45.0)].
do := [observe_violations(rest(-20.0)), observe_violations(rest(45.0))].
expect := [violations_line_at_minus_20 == rig_validate_text(), other_text_at_minus_20 == [], envelopes_sent_at_minus_20 == 0, violations_line_at_45 == "none"].
```

#### AC-UI-367.2 — Limit with rest outside is stored
- **Criterion:** Setting the hinge `min` to 10° on a bone whose rest is 5° sends one `cmd:bone.update` with `patch.joint = Hinge { min: 10° }`; the command returns no refusal (RIG stores the limit), the Violations line shows the warning, and the stored limit equals the sent value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [bone(rest_deg(5.0)), hinge()].
do := [set_hinge_min(10.0)].
expect := [envelopes_sent == 1, envelope == cmd:bone.update(patch(joint(Hinge(min(10.0))))), command_refused == false, violations_line_shows_warning == true, stored_limit_min == 10.0].
```

### REQ-UI-368 — One envelope per commit
- **Statement:** Each committed change sends exactly one `cmd:bone.update`.
- **Priority:** must

#### AC-UI-368.1 — Count
- **Criterion:** Changing four fields in turn sends four envelopes, one per commit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [hinge_bone()].
do := [change_fields_in_turn(4)].
expect := [envelopes_sent == 4, envelope_counts_per_commit == [1, 1, 1, 1], envelope_name == "bone.update"].
```

### REQ-UI-369 — Preview matches the limits
- **Statement:** The arc preview spans exactly the flex limits and marks the rest angle.
- **Priority:** must

#### AC-UI-369.1 — Geometry
- **Criterion:** For limits [−150°, 0°] and rest −20°, the arc spans 150° and the marker is at 20° from the upper limit, with a golden-image tolerance of 1 px.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.joint_constraints"), joint_fixture(limits_deg(-150.0, 0.0), rest_deg(-20.0))].
golden := stored_golden_image(criterion("AC-UI-369.1")).
tolerance := max_pixel_offset(1).
expect := [arc_span_deg == 150.0, marker_from_upper_limit_deg == 20.0].
```

### TEST-UI-365 — Field set per kind
- **Verifies:** AC-UI-365.1
- **Method:** ui-interaction

### TEST-UI-366 — Swing range
- **Verifies:** AC-UI-366.1
- **Method:** ui-interaction

### TEST-UI-367 — Rest violation
- **Verifies:** AC-UI-367.1, AC-UI-367.2
- **Method:** ui-interaction (AC-UI-367.1) and integration (AC-UI-367.2)

### TEST-UI-368 — One envelope per commit
- **Verifies:** AC-UI-368.1
- **Method:** ui-interaction

### TEST-UI-369 — Arc preview geometry
- **Verifies:** AC-UI-369.1
- **Method:** golden-image
