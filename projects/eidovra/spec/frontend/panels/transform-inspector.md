# Transform inspector

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-350 to REQ-UI-354 and REQ-UI-464.

## ui:panel.transform — Transform inspector

Shows and edits the local transform of the selected node or scene object. A node stores a `NodeTransform`
(`Trs(Transform)` or `Affine(Affine3)`, rulings-r1 R4.7, `data-model/asset-node.md`); a scene object stores a `Transform` (GEO: translation,
unit quaternion rotation, non-uniform scale). The `Trs` form is edited as described in the rest of this file; the `Affine` form follows the rules of § Affine nodes. Rotation is shown as Euler angles in degrees for editing and stored as a
quaternion; the conversion is a fixed, documented function (§ Rotation convention), so the displayed angles round-trip.

### Layout (px)

```
+-- Transform: node "crown" (oak_tree_17) --------------------------------------- [world|local] --+ 24
| Translation   X [ 0.000 ] m   Y [ 2.100 ] m   Z [ 0.000 ] m                                   | 24
| Rotation      X [ 0.0   ] °   Y [ 90.0  ] °   Z [ 0.0   ] °      order: ZYX                   | 24
| Scale         X [ 1.000 ]     Y [ 1.000 ]     Z [ 1.000 ]     [lock ratio ]                 | 24
| ------------------------------------------------------------------------------------------- |
| Reset transform   Copy   Paste                                                                | 24
+----------------------------------------------------------------------------------------------+
```

- Three fields per row, each 80 px wide, labels 14 px, row 24 px (`PROP_ROW_H`, `FIELD_H` = 22 px inside it).
- Units after the value: m for translation, ° for rotation (the Euler order is fixed to ZYX and shown),
  unitless for scale.
- The rows are, top to bottom: translation (y 24–48), rotation (48–72), scale (72–96), separator (96–100), action row (100–124).

### Rotation convention

Stored: unit quaternion `q = (w, x, y, z)` (GEO `Quat`). Displayed: intrinsic Z, then Y, then X Euler angles
`(θz, θy, θx)` in radians internally (`contracts.md` §7.1), in degrees on screen. The quaternion of an
Euler triple is `q = qz(θz) · qy(θy) · qx(θx)`, with half-angles `cz = cos(θz/2)`, `sz = sin(θz/2)`, and likewise
`cy, sy, cx, sx`:

```
w = cz·cy·cx + sz·sy·sx
x = cz·cy·sx − sz·sy·cx
y = cz·sy·cx + sz·cy·sx
z = sz·cy·cx − cz·sy·sx
```

Euler from quaternion (the normalized quaternion is used; `q` is divided by `sqrt(w²+x²+y²+z²)` first):

```
s   = clamp(2·(w·y − z·x), −1, 1)              // sin θy; clamp before asin
θy  = asin(s)                                  // in [−π/2, π/2]
if 1 − |s| ≥ 1e-12:                            // ordinary branch, |θy| < 90° − 8e-5°
    θz = atan2(2·(x·y + w·z), 1 − 2·(y² + z²))
    θx = atan2(2·(y·z + w·x), 1 − 2·(x² + y²))
else:                                          // gimbal branch, |θy| within 8e-5° of 90°
    θz = 0
    θx = atan2(s · 2·(x·y − w·z), 1 − 2·(x² + z²))
```

- Angles are then converted to degrees; `atan2` and `asin` come only from `eidovra-math` (`contracts.md` §10.3).
- The gimbal branch sets θz to 0 and puts the residual rotation into θx. The field shows the result and the tooltip
  "Gimbal lock: the Z and X angles combine; Z is shown as 0". The status line announces the lock (§ Accessibility).
- The band `|θy|` in [89.9°, 90°) uses the ordinary branch. Its conditioning grows as `1/cos θy`, which is at most about
  573 at 89.9°, so the round trip stays within 1e-9 there (AC-UI-351.2). Only the last 8e-5° use the gimbal branch.

Editing one angle (DEF-UI-R1-304): the panel takes the two unedited angles from the Euler triple derived from the
stored quaternion with the formulas above, at full `f64` precision, and never from the displayed text. Only the edited
field's value comes from the text. The new quaternion is then `q(θz', θy', θx')` with the formulas above, normalized. The
displayed text of the unedited fields does not change, because it is re-rounded from the same full-precision value.

### Affine nodes

`qry:node.get` returns the stored `NodeTransform`. When it is `Affine(Affine3)` (a bake whose result does not decompose exactly
into translation, rotation and scale, for example a result with shear), the panel never decomposes it, so nothing is displayed
that the node does not store:

- The Rotation and Scale rows are replaced by the read-only matrix `m` of `Affine3` (three rows of three values, 6 decimals, each
  row the corresponding row of the 3 × 3 matrix) and the heading text "Affine transform (not editable as rotation and scale)". The
  Euler convention and the gimbal tooltip do not apply.
- The Translation row shows `t` and stays editable. An edit sends one `cmd:node.set_transform` with `transform` =
  `NodeTransform::Affine` of the stored `Affine3` whose `t` is replaced and whose `m` is the stored `m`, bit for bit.
- Rotation, Scale, ratio lock and Paste are disabled with the reason "Node has an affine transform; use Reset transform to replace it with translation, rotation and scale." Copy is enabled.
- A refused edit (for example `err:validate.invalid_transform` with `reason` `translation_too_large`, or `err:node.generated_readonly`) shows its code and message
  in the error line, re-reads the node and leaves the field at the stored value.

### Data source

- `qry:node.get` for the selected node's transform; `qry:node.world_transforms` for the world-space readout
  when the mode is `world`.
- For a scene object: `qry:scene.objects`, which returns the object's authored `SceneObjectValue` (the base of every edit).
  `qry:scene.inspect_object` supplies only the effective transform read-out, never the base of a write (it carries
  overrides and grounding, which a write must not bake in).
- The target of the panel is `qry:selection.get` → the primary item of `SelectionSet` (§ Selection).

### Controls

| Control | Command |
|---|---|
| Translation field | Node (`Trs`): `cmd:node.set_transform` with `transform` = `NodeTransform::Trs` of the stored `Transform` whose translation is replaced (the rotation and scale are the stored values); node (`Affine`): § Affine nodes; scene object: `cmd:scene.object_update` `{ ..., object, value }` with `value` = the authored `SceneObjectValue` from `qry:scene.objects` whose `transform.translation` is replaced |
| Rotation field | Node (`Trs`): `cmd:node.set_transform` with `NodeTransform::Trs` of the stored `Transform` whose rotation is the quaternion of the rule above; node (`Affine`): disabled; scene object: `cmd:scene.object_update` with `value` = the same authored value with its `transform.rotation` replaced |
| Scale field | Node (`Trs`): `cmd:node.set_transform` with `NodeTransform::Trs` of the stored `Transform` whose scale is replaced; node (`Affine`): disabled; ratio lock applies the same value to the other two axes before sending; scene object: `cmd:scene.object_update` with `value` = the same authored value with its `transform.scale` replaced |
| Reset transform | Node (either variant): `cmd:node.set_transform` with `NodeTransform::IDENTITY` (a `Trs`; on an `Affine` node it replaces the variant); scene object: `cmd:scene.object_update` with `value` = the same authored value with the identity transform in `transform`, all other fields unchanged |
| Copy / Paste | Copy: the local action `CopyText` (`common.md` §6), whose text is the 9 numbers of a `Trs` node or scene object (an `Affine` node copies the 12 numbers of `m` then `t`, and Paste is disabled for it). Paste parses the text (a pure function of the text: nine decimal numbers in the displayed units) and sends one command with all nine values |
| world / local toggle | View state only (`PanelLocalState`, no command) |

A scene-object command replaces the whole object value (`cmd:scene.object_update` replaces the authored object,
`environments/commands-scene.md`); the panel therefore always builds `value` from the authored object just read through
`qry:scene.objects`, so no other field changes and no effective (overridden or grounded) value is written back. The envelope carries `precondition: Some(expected)` where the target has an `expected_revision`, and a
refused precondition shows its `err:` code and re-reads the object (`common.md` §4.2).

A field edit is one envelope. Multiple fields changed in one Paste are one envelope.

### Selection

The panel follows the primary item: the primary item of `SelectionSet` read through `qry:selection.get`
(`frontend/interactions/selection-commands.md` §1). The primary is `None` only when `selection.items` is empty, so the
panel shows the Not applicable state in that case. A multi-selection shows the transform of the primary item, with the
notice "Editing primary item only", and no edit is sent for the other items.

If the primary is a kind this panel does not edit (a layer or a bone), the panel shows the Not applicable state with the
text "Transform applies to nodes and scene objects; the primary item is a layer." (or "a bone").

### States

| State | Text |
|---|---|
| Not applicable | "Select a node or scene object to edit its transform." |
| Locked node | Fields disabled with the reason "Node is locked by its owner" (DATA rule) |
| Error | `code — message` with Retry |

### Context menu

Reset transform (`cmd:node.set_transform` or `cmd:scene.object_update` as above); Copy (local action `CopyText`); Paste (`cmd:node.set_transform` or `cmd:scene.object_update` as above, disabled for an `Affine` node); Show in viewport
(a viewport view change that centres the viewport on the node; it sends no command and is not a `LocalAction`).

### Keyboard

Tab moves field to field in the order X, Y, Z of each row. Up and Down change a translation field by 0.01 m
(Shift: 0.1 m), a rotation field by 1° (Shift: 15°), a scale field by 0.01. Enter commits; Escape restores.

### Accessibility

Each field's accessible name is "Translation X, metres" and the rest of the rows; the value is announced with its unit.
Gimbal lock is announced as a status message.

### Native and browser

Identical. Clipboard uses PLAT's clipboard effect (`contracts.md` §5, `Clipboard`).

### REQ-UI-350 — Field layout and units
- **Statement:** The inspector shows translation in metres (3 decimals), rotation in degrees (1 decimal) with order ZYX, and scale unitless (3 decimals), in the layout above.
- **Priority:** must

#### AC-UI-350.1 — Display precision
- **Criterion:** A translation of 2.1 m displays "2.100", a rotation of 90 degrees displays "90.0", a scale of 1 displays "1.000", at scale 1.0 in the golden image.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.transform"), transform_fixture(translation_m(2.1), rotation_deg(90.0), scale(1.0)), scale_factor(1.0)].
golden := stored_golden_image(criterion("AC-UI-350.1")).
tolerance := exact.
expect := [shown_translation == "2.100", shown_rotation == "90.0", shown_scale == "1.000"].
```

### REQ-UI-351 — Euler round trip
- **Statement:** For any quaternion produced by an Euler triple with |θy| < 89.9°, converting to Euler with the formulas of § Rotation convention and back reproduces the quaternion within 1e-12 componentwise. For 89.9° ≤ |θy| < 90° the bound is 1e-9.
- **Priority:** must

#### AC-UI-351.1 — Round trip tolerance
- **Criterion:** Over 100 000 random Euler triples with |θy| < 89.9°, the maximum componentwise error of quaternion → Euler → quaternion is at most 1e-12.
- **Verification:** property
- **Class:** approximate
```formal
statement := all(E, ui.euler_deg, holds(f64.abs(theta_y(E)) < 89.9) => holds(ui.quat_max_component_diff(ui.quat_of_euler(E), ui.quat_of_euler(ui.euler_of_quat(ui.quat_of_euler(E)))) =< 1.0e-12)).
evidence := sampled(gen.EulerDegBand(0.0, 89.9), 100000).
```

#### AC-UI-351.2 — Band from 89.9° to 90°
- **Criterion:** Over 10 000 random Euler triples with 89.9° ≤ |θy| < 90°, the maximum componentwise round-trip error is at most 1e-9, and the ordinary branch is used (the gimbal branch needs 1 − |s| < 1e-12, which these triples do not reach, so θz is never forced to 0).
- **Verification:** property
- **Class:** approximate
```formal
statement := all(E, ui.euler_deg, holds(f64.abs(theta_y(E)) >= 89.9 and f64.abs(theta_y(E)) < 90.0) => holds(ui.quat_max_component_diff(ui.quat_of_euler(E), ui.quat_of_euler(ui.euler_of_quat(ui.quat_of_euler(E)))) =< 1.0e-9 and 1.0 - f64.abs(ui.euler_sin_y(ui.quat_of_euler(E))) >= 1.0e-12)).
evidence := sampled(gen.EulerDegBand(89.9, 90.0), 10000).
```

#### AC-UI-351.3 — Gimbal branch
- **Criterion:** For θy = 90° exactly (s = 1), θz = 30° and θx = 20°, the quaternion round trip is within 1e-9 componentwise, the returned θz is 0 and the tooltip "Gimbal lock" is shown.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(ui.quat_max_component_diff(ui.quat_of_euler(ui.euler_deg(30.0, 90.0, 20.0)), ui.quat_of_euler(ui.euler_of_quat(ui.quat_of_euler(ui.euler_deg(30.0, 90.0, 20.0))))) =< 1.0e-9 and theta_z(ui.euler_of_quat(ui.quat_of_euler(ui.euler_deg(30.0, 90.0, 20.0)))) == 0.0 and str.slice(ui.gimbal_tooltip(ui.quat_of_euler(ui.euler_deg(30.0, 90.0, 20.0))), 0, 11) == "Gimbal lock").
evidence := concrete.
```

### REQ-UI-352 — One command per edit
- **Statement:** Each committed field edit, Paste and Reset sends exactly one `cmd:node.set_transform` (or the scene-object form).
- **Priority:** must

#### AC-UI-352.1 — Envelope count
- **Criterion:** Each of the 9 fields, Paste and Reset sends exactly one envelope per commit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [trs_node("crown")].
do := [commit_each_field(9), paste(), reset()].
expect := [commit_count == 11, envelopes_per_commit_all_one == true, envelopes_per_commit_total == 11].
```

### REQ-UI-353 — Primary item on multi-selection
- **Statement:** For a multi-selection the panel shows and edits only the primary item (the primary item of `SelectionSet`) and says so.
- **Priority:** must

#### AC-UI-353.1 — Only the primary changes
- **Criterion:** Editing a field with 5 items selected sends one envelope whose target is the primary item id and the notice is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [selection_of(5), primary_item("crown")].
do := [edit_field("Translation X", 1.0)].
expect := [envelopes_sent == 1, envelope_target == primary_item_id(), notice_shown == "Editing primary item only"].
```

### REQ-UI-354 — Scale ratio lock
- **Statement:** With the ratio lock on, a change to one scale axis sets the other two to the same value in the same envelope.
- **Priority:** must

#### AC-UI-354.1 — Locked ratio
- **Criterion:** With the lock on and scale (1, 1, 1), setting X to 2 sends one envelope with scale (2, 2, 2).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [trs_node(scale(1.0, 1.0, 1.0)), ratio_lock(on)].
do := [set_scale_x(2.0)].
expect := [envelopes_sent == 1, envelope == cmd:node.set_transform(Trs(scale(2.0, 2.0, 2.0)))].
```

#### AC-UI-354.2 — Unedited rotation axes keep their stored value
- **Criterion:** A node has rotation X = 37.25°, Y = 0°, Z = 0° stored in its quaternion and displays "37.3" for X. Editing Z to 10° sends one envelope; the X angle derived from the new quaternion equals 37.25° within 1e-9°, and the field text for X is still "37.3".
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(f64.abs(rotation_x_deg(edit_rotation_z(stored_rotation(37.25, 0.0, 0.0), 10.0)) - 37.25) =< 1.0e-9 and rotation_x_text(edit_rotation_z(stored_rotation(37.25, 0.0, 0.0), 10.0)) == "37.3" and envelopes_for_edit(edit_rotation_z(stored_rotation(37.25, 0.0, 0.0), 10.0)) == 1).
evidence := concrete.
```

### REQ-UI-464 — Affine nodes are shown and edited without loss
- **Statement:** A node whose stored transform is `NodeTransform::Affine` is never decomposed: the panel shows `m` and `t` read-only except `t`, edits only the translation, and keeps `m` unchanged in every envelope it sends.
- **Priority:** must

#### AC-UI-464.1 — Affine node with shear
- **Criterion:** For a node whose stored transform is `Affine { m: rows (1, 0.5, 0), (0, 1, 0), (0, 0, 1), t: (1, 2, 3) }` the panel shows the heading "Affine transform (not editable as rotation and scale)", the matrix rows "1.000000 0.500000 0.000000", "0.000000 1.000000 0.000000" and "0.000000 0.000000 1.000000", the Translation row 1.000, 2.000, 3.000, and disables Rotation, Scale, ratio lock and Paste with the reason text of § Affine nodes; editing translation X to 4 sends exactly 1 `cmd:node.set_transform` whose `transform` is `NodeTransform::Affine` with `t` = (4, 2, 3) and `m` bit-identical to the stored `m`; Reset sends exactly 1 envelope with `NodeTransform::IDENTITY`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [affine_node(m([[1.0, 0.5, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]), t(1.0, 2.0, 3.0))].
do := [observe_panel(), edit_translation_x(4.0), reset_transform()].
expect := [heading == "Affine transform (not editable as rotation and scale)", matrix_rows == ["1.000000 0.500000 0.000000", "0.000000 1.000000 0.000000", "0.000000 0.000000 1.000000"], translation_row == ["1.000", "2.000", "3.000"], disabled_controls == ["Rotation", "Scale", "ratio lock", "Paste"], disabled_reason == "Node has an affine transform; use Reset transform to replace it with translation, rotation and scale.", translation_envelopes == [cmd:node.set_transform(Affine(t(4.0, 2.0, 3.0), m_bit_identical_to_stored()))], reset_envelopes == [cmd:node.set_transform(IDENTITY())]].
```

#### AC-UI-464.2 — Trs node payload is the full variant
- **Criterion:** For a node with stored `Trs` translation (0, 0, 0), rotation identity and scale (2, 2, 2), editing translation Y to 5 sends exactly 1 `cmd:node.set_transform` whose `transform` is `NodeTransform::Trs` with translation (0, 5, 0), rotation identity and scale (2, 2, 2); a stored `t` of 2 000 000 m typed into X (above `MAX_TRANSLATION_M`) is refused with `err:validate.invalid_transform` and `reason` `translation_too_large`, shown in the error line, and the field text returns to the stored value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [trs_node(translation(0.0, 0.0, 0.0), rotation_identity(), scale(2.0, 2.0, 2.0))].
do := [enter_translation_y(5.0), enter_translation_x(2000000.0)].
expect := [envelopes_after_y == 1, envelope == cmd:node.set_transform(Trs(translation(0.0, 5.0, 0.0), rotation_identity(), scale(2.0, 2.0, 2.0))), refusal == Err("validate.invalid_transform"), refusal_reason == "translation_too_large", error_line_shown == true, field_text_after_refusal == stored_field_text_x].
```

### TEST-UI-464 — Affine nodes
- **Verifies:** AC-UI-464.1, AC-UI-464.2
- **Method:** ui-interaction

### TEST-UI-350 — Display precision
- **Verifies:** AC-UI-350.1
- **Method:** golden-image

### TEST-UI-351 — Euler round trip
- **Verifies:** AC-UI-351.1, AC-UI-351.2, AC-UI-351.3
- **Method:** property

### TEST-UI-352 — One envelope per commit
- **Verifies:** AC-UI-352.1
- **Method:** ui-interaction

### TEST-UI-353 — Primary item
- **Verifies:** AC-UI-353.1
- **Method:** ui-interaction

### TEST-UI-354 — Ratio lock
- **Verifies:** AC-UI-354.1, AC-UI-354.2
- **Method:** ui-interaction

## References

- Quaternion ↔ Euler conversion for the Z-Y-X (roll-pitch-yaw) order: the formulas above are the standard ones for
  `q = qz·qy·qx`; they are derived from the product of the three axis quaternions and checked against the rotation
  matrix `R = Rz·Ry·Rx`. Background: https://en.wikipedia.org/wiki/Conversion_between_quaternions_and_Euler_angles
- Gimbal lock: https://en.wikipedia.org/wiki/Gimbal_lock
