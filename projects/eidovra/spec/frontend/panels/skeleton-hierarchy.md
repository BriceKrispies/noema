# Skeleton hierarchy

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-360 to REQ-UI-364.

## ui:panel.skeleton — Skeleton hierarchy

The bone tree of the active skeleton (the `Skeleton` component of the selected node; no session value names it) (RIG `Skeleton`, `Bone`, `BoneId`): bind-pose hierarchy, bone names,
socket and contact markers, and the IK chains that use each bone. Bones are created by
`cmd:bone.create` and `cmd:rig.generate_skeleton`, reparented and removed here.

### Layout (px)

```
+-- Skeleton: fox_creature (bind pose) -------------------------------------- [+bone] [gen] --+ 24
| v pelvis                                          bind rest                                  | 20
|     v spine_01                                    socket: mouth                              | 20
|         v chest                                   IK: fore_R                                 | 20
|             > neck_01                                                                        | 20
|     > leg_L_upper                                 length 0.42 m                              | 20
| ----------------------------------------------------------------------------------------------- |
| 24 bones · 1 selected · 0 unbound skin influences                                            | 20
+---------------------------------------------------------------------------------------------+
```

- Rows 20 px, indent 14 px. Right-side columns: IK chain names, socket names, and bone length (metres,
  3 decimals). Column widths are local state.

### Rigidity and restrictions (RIG, ADR-0555)

Bone lengths are fixed by the rig: no control in this panel changes a length or scales a bone. Lengths
change only through `cmd:bone.update` in the bind pose, which the owner validates.

### Data source

- `qry:rig.evaluate` for the rest and bind transforms used in the tooltip (bind world position).
- `qry:rig.validate` for warnings per bone (cycles, missing parent, zero length).
- `qry:skin.deform` is not read here; skin status is shown only as the counter of unbound influences from
  `qry:rig.validate`.
- Socket and IK membership from `qry:rig.validate` and the RIG query list.

### Controls

| Control | Command |
|---|---|
| `+bone` | `cmd:bone.create` under the selected bone, or as the root when the skeleton has no bone (`parent: None` is allowed only then, RIG V15). Disabled with the reason "Generate the skeleton first with gen" when the selected node has no `Skeleton` component (DEF-UI-R1-352: `bone.create` is defined on an existing skeleton; the panel does not create one) |
| `gen` | `cmd:rig.generate_skeleton` `{ document, asset, node, options }` for the selected node, enabled when the node has a Geometry component and no `Skeleton` component |
| Name (F2) | `cmd:bone.update` with `name` |
| Drag bone onto bone | `cmd:bone.update` with `parent` (reparent; cycles refused before the command by checking the local parent map) |
| Context > Remove | `cmd:bone.remove` after the dry run shows the sockets, IK targets and skin weights that refer to it |
| Context > Set bind pose here | `cmd:rig.set_bind_pose` |

Refusals: a drop that would make a bone its own ancestor sends nothing and shows "A bone cannot be its own
ancestor". Removing a bone that a skin refers to shows the referrer list first (dry run, DATA policy).

### Selection

- Bone rows select `SelectionTarget::Bone(BoneId)`. Shift and Ctrl behave as in the layer panel.
- Socket rows (listed under their bone, and selected by the context entry "Select sockets") select
  `SelectionTarget::Socket(Id<Socket>)` through `cmd:selection.set`. The bones and sockets are one set: a plain click on a
  socket replaces the whole set, and Ctrl-click on a socket toggles it beside the selected bones.
- Selecting a bone is mirrored in the viewport skeleton overlay and in the joint and IK panels.

### States

| State | Text |
|---|---|
| No skeleton | "This node has no skeleton. Use gen to create one from its geometry." |
| Skeleton with zero bones | "This skeleton has no bones. Use + bone." |
| Warnings present | Footer count "N warnings"; each warned row shows a 2 px warning bar |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Add child bone; Rename; Remove; Set bind pose here; Expand all; Collapse all; Select sockets; Select IK
chains.

### Keyboard

Tree model. Alt+Up and Alt+Down are not bound in this panel (DEF-UI-R1-352): RIG defines no sibling order (its
`ordinal` is the left/right naming index of `BoneRole` and `BoneSide`, and `cmd:bone.update` changes it only under V06),
so a reorder key would have no meaning. Reordering bones is not a feature of this panel.

### Accessibility

Tree role; each row's name includes its name, its child count and warnings ("spine_01, 2 children, one
warning").

### Native and browser

Identical.

### REQ-UI-360 — Bone tree from rig query
- **Statement:** The panel lists bones in the rig's hierarchy order, indented by depth, with names and counts from `qry:rig.evaluate`.
- **Priority:** must

#### AC-UI-360.1 — Depth and order
- **Criterion:** For a skeleton of 24 bones with maximum depth 6, the rows are in the query's depth-first order, each indented 14 px × depth, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(bone_rows(skeleton(24, 6))) == 24 and max_depth(skeleton(24, 6)) == 6 and bone_rows(skeleton(24, 6)) == depth_first_order(skeleton(24, 6)) and array.all(bone_rows(skeleton(24, 6)), R => indent_px(R) == 14 * depth(R))).
evidence := concrete.
```

### REQ-UI-361 — Reparent refuses cycles without a command
- **Statement:** A drop that would make a bone its own ancestor is refused before any envelope is sent.
- **Priority:** must

#### AC-UI-361.1 — No envelope on cycle
- **Criterion:** Dropping a bone onto one of its descendants sends zero envelopes and shows the refusal text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [bone_with_descendants()].
do := [drop_bone_onto_descendant()].
expect := [envelopes_sent == 0, refusal_text == "A bone cannot be its own ancestor"].
```

### REQ-UI-362 — Bone length is read-only here
- **Statement:** The panel has no control that changes a bone length, and no envelope it sends changes a length.
- **Priority:** must

#### AC-UI-362.1 — No length command
- **Criterion:** Static analysis of this panel's command list finds no `cmd:bone.update` payload containing a length field, across all panel actions.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(bone_update_length_fields(panel_action_payloads())) == 0).
evidence := static("static analysis of the panel command list for cmd:bone.update payloads with a length field").
```

### REQ-UI-363 — Remove shows referrers
- **Statement:** Remove runs a dry run of `cmd:bone.remove` and lists sockets, IK targets and skin references before the real removal.
- **Priority:** must

#### AC-UI-363.1 — Dry run precedes removal
- **Criterion:** Each Remove sends one dry-run envelope before any real envelope, verified over 20 removals.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [bones(20)].
do := [remove_each_bone(20)].
expect := [dry_run_envelopes == 20, real_envelopes_before_own_dry_run == 0].
```

### REQ-UI-364 — Warnings shown per row
- **Statement:** Each row with a `qry:rig.validate` warning shows the warning bar and the warning text on hover.
- **Priority:** must

#### AC-UI-364.1 — Warning rows
- **Criterion:** For a skeleton with 3 warned bones, exactly 3 rows show the warning bar and the footer reads "3 warnings".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [skeleton_with_warned_bones(3)].
do := [open_panel("ui:panel.skeleton")].
expect := [rows_with_warning_bar == 3, footer_text == "3 warnings"].
```

### TEST-UI-360 — Bone order
- **Verifies:** AC-UI-360.1
- **Method:** unit

### TEST-UI-361 — Cycle refusal
- **Verifies:** AC-UI-361.1
- **Method:** ui-interaction

### TEST-UI-362 — No length command
- **Verifies:** AC-UI-362.1
- **Method:** static-analysis

### TEST-UI-363 — Remove dry run
- **Verifies:** AC-UI-363.1
- **Method:** ui-interaction

### TEST-UI-364 — Warning rows
- **Verifies:** AC-UI-364.1
- **Method:** ui-interaction
