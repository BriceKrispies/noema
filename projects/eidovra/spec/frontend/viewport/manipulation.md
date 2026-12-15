# Manipulation in the viewport: joints, IK targets, physics, gizmos, comparison

Owner: UI. This file specifies how pointer drags in the viewport become commands. The general
drag lifecycle (press, preview, release, one command, cancel) is defined in
`interactions/state-machines.md` §3 and is not repeated here; this file says which command each
manipulation issues, what its preview shows, and its geometry, hit areas and snapping. Keyboard forms of
every manipulation are in `interactions/state-machines.md` §7 and `accessibility/keyboard-focus.md` §3.

Rule for every manipulation in this file, unless §3.1 names the streamed exception (ADR-0977):

1. Press starts a preview. The preview is transient UI state. It issues no command.
2. Motion updates the preview only.
3. Release issues exactly one command with the final value, or none if the value equals the
   starting value (contracts.md §4 for command semantics; `interactions/state-machines.md` §4.3). A `Multi`
   release is one `Command::Transaction` (§4.6).
4. Cancel (Esc, or pointer capture loss) discards the preview and issues no command.

ADR-0995 keeps camera pan and collider moves on this rule. Body drags are the only streamed manipulation.

## 1. Manipulation targets

### type:ManipulationTarget

- **Owner:** UI

```rust
pub enum ManipulationTarget {
    BoneRotation { asset: Id<Asset>, node: Id<Node>, bone: Id<Bone> },      // §2.1, pose.set_bone
    IkEndEffector { asset: Id<Asset>, node: Id<Node>, chain: Id<IkChain> }, // §2.2, pose.set_ik_target
    IkPole { asset: Id<Asset>, node: Id<Node>, chain: Id<IkChain> },        // §2.2, pose.set_ik_target
    PhysicsBody { body: BodyId, anchor: AnchorRef },                        // §3.1, sim.drag_attachment on `anchor`; BodyId and AnchorRef of physics/sandbox-control.md §2
    PhysicsImpulse { body: BodyId },                                        // §3.2, sim.apply_impulse; BodyId of physics/sandbox-control.md §2
    PhysicsCollider { collider: ColliderId },                               // §3.4, sim.move_collider; ColliderId of physics/sandbox-control.md §2.1
    StoredNode { asset: Id<Asset>, node: Id<Node> },                        // §4.6, node.set_transform
    GeneratedNode { asset: Id<Asset>, node: Id<Node> },                     // §4.6, EDIT override entry
    SceneObject { scene: Id<Scene>, object: Id<SceneObject> },              // §4.6, scene.object_update
    KeyLight,                                                               // overlays-inspection.md §7; ART key light (ADR-0417)
    PixelSelection { sprite: Id<Sprite> },                                  // §4.6, mask.move
    Guide { sprite: Id<Sprite>, guide: Id<Guide> },                         // overlays-inspection.md §3.2
}
```

- `PhysicsBody`, `PhysicsImpulse` and `PhysicsCollider` identify their PHY object by PHY's stable identifiers, `BodyId`,
  `AnchorRef` and `ColliderId` (`physics/sandbox-control.md` §2 and §2.1). No `Id<PhysicsBody>` and no `u32` body or
  sandbox index appears in this area; PHY has no `Id<PhysicsBody>` (a body belongs to a node). A drag that outlives a
  sandbox re-initialisation is cancelled and issues the release of §3.1.
- **`at_step` (DEF-UI-R7-603).** Every `sim.*` command of §3 carries `at_step`. The viewport writes it: the transition that builds and applies the command reads
  `state.step` of the session's sandbox in that same call (the value `qry:sim.state` reports as `SimStateSummary.step`) and sets `at_step` to it. The
  "next step" of `physics/sandbox-control.md` §3 is that `state.step`, because PHY accepts the command only when `at_step == state.step` at the time it is
  applied; building and applying happen in one call, so the two values are equal and no stale value exists. The core does not fill the field and no
  other query supplies it. `TEST-UI-530` checks a streamed drag against a running sandbox for zero `err:sim.input_out_of_range`.
- **Stored or generated node (DEF-UI-R1-507).** A node of an asset is a `StoredNode` when it is in `Asset.nodes`
  (DATA). It is a `GeneratedNode` when it exists only in the effective tree of a generator instance (ADR-0206).
  The choice is made at press from that lookup and is not a user option. The gizmo of a generated node commits as
  an EDIT transform override (`cmd:override.entry_set` when the node already has a transform entry, otherwise
  `cmd:override.entry_add` with a transform entry), anchored as ADR-0502 states. ADR-0500 and ADR-0505 make the
  override, not the stored tree, the place where a manual transform of generated data lives.
- Each variant has a `ManipulationKind` used by the state machine (`interactions/state-machines.md` §1.1):
  `Preview` (every variant except the body drag, including the camera pan and orbit of §7 and the collider move of
  §3.4), `Streamed` (`PhysicsBody` only, ADR-0977).
- **Document field (rulings-r1 R3.6).** Every command a manipulation issues carries `document: Id<Document>`, the
  document of the active selection (`interactions/selection-commands.md` §1). The payloads written in this file give
  the fields that this area sets; the `document` field of each is set from that document.

## 2. Joint and IK manipulation

### 2.1 Joint rotation (bone handle)

- **Handle:** a ring of radius `JOINT_RING_PT = 28` logical points centred on the bone head,
  drawn in the view plane. Hit thickness `10` points for pointer input. Touch hit thickness is
  `TOUCH_HIT_MIN_PT = 32` points (§4.2 rule for touch, `interactions/input-mapping.md` §4.4).
- **Press:** the pointer's angle `theta0` about the head in the view plane is recorded:
  `theta0 = atan2(p.y - head.y, p.x - head.x)` in screen space (eidovra-math `atan2`, contracts.md §10).
- **Drag:** `delta = wrap_pi(theta - theta0)` where `wrap_pi` maps to `(-pi, pi]`.
  Shift and Ctrl are read at each move that updates the preview (`interactions/input-mapping.md` §1; AC-UI-511.4):
  when Shift is held at that move, `delta` snaps to multiples of `JOINT_SNAP_RAD = pi/12` (15 degrees);
  when Ctrl is held at that move, snapping is disabled for that move. The modifiers of the release move decide
  the committed value.
- **Rotation frame and formula (DEF-UI-R1-503).** The view normal is `n_w` (world space): the projection's depth
  direction `w` of `projection.md` §2 for orthographic views, or the view direction of `PerspectiveInspect` for
  Perspective. The bone's rotation `rot0` is its local rotation relative to its parent, which RIG stores as
  `Bone.rotation` and which takes the parent's frame as its input. `P` is the world rotation of the bone's parent
  at the pose being edited. The rotation axis is expressed in the parent frame:

```
a        = conj(P) * n_w                            // unit axis in the parent frame (conj(P) = P^-1 for unit quaternions)
rot_new  = Quat::from_axis_angle(a, delta) * rot0   // left multiplication rotates about a in the parent frame
```

  Quaternion composition is GEO's (`Quat`), with `eidovra-math` for `sin` and `cos` of the half angle.
  Equivalently, `rot0 * from_axis_angle(conj(rot0) * a, delta)` gives the same `rot_new`; the left form is the one
  specified.
- **Worked example.** Parent `P = identity`, `rot0 = Rz(90 degrees)` (the bone points along +Y in the parent frame),
  orthographic view with `n_w = +Z`, drag `delta = 30 degrees`. Then `a = +Z`, `rot_new = Rz(30) * Rz(90) = Rz(120)`.
  The rest direction is +X, so the head-to-tail direction is +Y before the drag (90 degrees from +X) and 120 degrees
  from +X after it. It turns 30 degrees about +Z, and its Z component stays zero, so it moves only in the view plane.
- **Unit test (TEST-UI-552):** for 1000 random `rot0` and parents, with `n_w` the view normal, the head-to-tail
  direction `d = rot_new * d_rest` satisfies `dot(d_new, n_w) == dot(d_old, n_w)` to `1e-12`. Any rotation about
  a different axis fails it.
- **Joint limits (DEF-UI-R7-604):** the viewport does not clamp by its own rule. RIG's `JointLimit` is applied by RIG's evaluation (`transform-fk.md` §3 and
  step E4). For every preview frame and for the release, the viewport asks `qry:rig.evaluate { asset, node, pose }` of RIG, with `pose` the session
  pose (`qry:pose.session`, or `Pose::rest()` when none) in which the entry of the dragged bone has the rotation `rot_new`. The result type is `Evaluation`, and the
  clamped rotation is `Evaluation.pose.bones[bone].rotation`. The preview shows `Evaluation.pose`, and the release command carries that rotation.
  `qry:pose.limit_status` only flags violated limits (the dashed limit of `overlays-inspection.md` §6.2); it returns no rotation. A rotation that a ball
  limit refuses as input (`err:pose.invalid_value`, `rule = swing_beyond_90`) is shown by the error rule below.
- **Commit:** `pose.set_bone { document, asset, node, bone, rotation, translation }` once on release (RIG `pose.set_bone`, session, not undoable), where `rotation`
  is the clamped rotation of the limit rule above (equal to `rot_new` when no limit clamps) and `translation` is the rest translation.
- **Error handling:** if `pose.set_bone` returns `err:pose.invalid_value`, the preview is discarded,
  and the status line shows the error text. The pose is unchanged.

### 2.2 IK end effector and pole

- **End-effector handle:** a square of `IK_HANDLE_PT = 10` logical points at the target position, with a line to
  the chain's last joint. Touch hit area: a square of `TOUCH_HIT_MIN_PT = 32` points.
- **Pole handle:** a diamond of `10` points at the pole position. Touch hit area: a square of `32` points.
- **Press:** the target's current position is projected to screen; the offset from pointer to
  handle centre is recorded so the handle does not jump on press.
- **Drag plane:** for orthographic views the drag plane is perpendicular to the view direction and
  passes through the target's current position. The pointer ray is intersected with it:

```
ray(p) = origin + t * dir            // dir = view direction (unit), origin from the pointer unprojected at the near plane
t      = dot(target0 - origin, n) / dot(dir, n)          // n = view direction (unit)
point  = origin + t * dir                                 // on the drag plane
target = point + offset_world                             // offset from press, world metres
```

  For Perspective, the drag plane is the plane through the target perpendicular to the eye
  direction. Degenerate cases (`dot(dir, n) == 0`) cannot occur for ortho views; for Perspective
  the ray is parallel to the plane only when the pointer leaves the view, and the preview is then
  frozen at its last valid value.
- **Preview:** the RIG solver's pose for `IkTargetState { position: target, .. }` is requested as a
  query (`qry:pose.*` of RIG, not a command) and the solved joints are drawn as the ghost. The
  target handle is drawn at `target` even when the chain cannot reach it; the reach ring of §2.3
  shows the limit.
- **Commit payload (DEF-UI-R7-584).** `cmd:pose.set_ik_target` takes `state: IkTargetState`, a full value, and has no patch form; the viewport therefore reads the
  current state and sends all of its fields. The base state `S0` is the effective state of RIG's rule (`rigging/ik.md` §3), built by a pure function from the
  session pose (`qry:pose.session`) and the authored chain (`Skeleton.ik_chains[chain]`, read with `qry:asset.get`): when the session pose has an entry
  for `chain`, `S0` is that `IkTargetState`; otherwise
  `S0 = IkTargetState { position: chain.target.position, orientation: chain.target.orientation, pole: chain.pole.map(|p| p.position), weight: chain.weight, enabled: true }`.
  The end effector commits `pose.set_ik_target { document, asset, node, chain, state: IkTargetState { position: target, ..S0 } }` once on release (RIG, session); every field
  other than `position` equals the field of `S0`. `target` is a skeleton-space position in metres: the drag-plane point of the plane rule below, converted from world
  metres by the inverse of the node's world transform (`qry:node.world_transforms`).
- **Snapping:** the target snaps to the object-space lattice of `1 / pixels_per_metre` metres
  (art direction `pixels_per_metre`, contracts.md §7.1) on the two drag-plane axes unless `Ctrl`
  is held at the release move. Snapping uses round-half-even on the lattice index.
- **Pole (DEF-UI-R1-526).** The pole is a `ManipulationTarget::IkPole` and uses the same drag plane.
  - The pole position is clamped to be at least `POLE_MIN_OFFSET_M = 0.01` from the chain root line (otherwise the
    pole sign is undefined, RIG `PoleTarget`). The preview draws the clamped position.
  - **Commit:** `pose.set_ik_target { document, asset, node, chain, state: IkTargetState { pole: Some(clamped_pole_position), ..S0 } }` on release. The `pole` field of
    `IkTargetState` has the type `Option<Vec3>` (skeleton space, metres; `rigging/data-structures.md` §5.2), so it is written as `Some(position)`, and it is the only field
    that differs from `S0`. The patch type `FieldPatch<T>` (`Keep`, `Clear`, `Set`) belongs to `cmd:ik.chain_update` and is not used by the viewport.
  - **Errors:** `err:pose.invalid_value` discards the preview and shows the error as a notification (§4.7).
  - **Test:** TEST-UI-553 drags a pole 40 times, checks that exactly one `pose.set_ik_target` is issued per drag, that
    only the `pole` field differs from `S0` (position, orientation, weight and enabled are equal field by field), and that the committed position is the clamped position. TEST-UI-527 checks the same for
    an end-effector drag: only `position` differs.

### 2.3 Reach ring

- Drawn when `IkReach` overlay is on (`overlays-inspection.md` §1) or while an end effector is
  dragged.
- **Radius (DEF-UI-R1-527).** `R = sum of link lengths of the chain` (metres). Its screen radius in logical points is
  `R_pt = R * P_px * z`, where `P_px = pixels_per_metre` (art direction, contracts.md §7.1, measured along the
  projection's horizontal axis) and `z` is the display zoom (logical points per canonical pixel). The ring is drawn
  as a circle of radius `R_pt` in the view plane. Foreshortening of the vertical axis in Dimetric views is not applied
  to the ring: it is a reach indicator, not a projected sphere, and this is stated as the rule.
- Drawn as a dashed circle (`6` on, `4` off, logical points), width `1.5` points, in the IK reach colour of
  `accessibility/colour-blind.md` §2.2 (dark yellow, the lightness variant of `#F0E442`). The dash and the colour are both used, so
  it is identifiable without colour.
- Reach is a view-plane circle in ortho views and a sphere projected to its silhouette in
  Perspective (the silhouette radius is `R_pt` at the eye distance of §5 of `viewport/state.md`).

## 3. Physics interaction

### 3.1 Drag a body (streamed, ADR-0977)

- **Enabled only** when the Physics workspace sandbox is initialised and playing or paused
  (`sim.init` has run; PHY `SimState`). Otherwise press does nothing.
- **Hit test:** a ray from the pointer through the view (`qry:viewport.hit_test`, `commands.md` §3, kind
  `PhysicsBody`) against the colliders of dynamic bodies. The nearest hit (smallest `t`) wins. A tie is broken by the
  lower `BodyId` order (derived `Ord`, `physics/sandbox-control.md` §2).
- **Anchor:** a body drag moves one PHY anchor target. On a hit, the viewport issues `qry:sim.body` with the hit `BodyId`
  (`physics/queries.md`) and takes the first element of `BodyView.anchors` (in `AnchorRef` order) as the drag anchor. It never reads
  `SimState::anchor_ids`. A body whose `BodyView.anchors` is empty is not draggable: the press does nothing and no command is issued.
- **Press:** `BodyDrag { body: BodyId, anchor: AnchorRef, grab_local: Vec3, plane }` is recorded: `grab_local` is the grab point in
  body-local space, the drag plane as in §2.2.
- **Drag:** each UI frame the world target `position` is computed by the §2.2 plane rule, and
  `sim.drag_attachment { anchor, position, at_step }` is issued at most once per UI frame (coalesced
  to the last pointer position). This is the exception of ADR-0977: streamed commands are session
  state and are not undoable (PHY `DragAttachmentArgs`). Streaming is needed so the simulation
  responds while the pointer moves.
- **Release:** the release command is `cmd:sim.drag_release { anchor, at_step }` (`physics/commands.md`), which sets the
  anchor target back to its rest position. `cmd:sim.release_forces` is never issued for a body drag, because it clears every
  applied force and does not touch the anchor target. The release is issued exactly once per drag.
- **Cancel:** Esc releases the attachment exactly as release does. Cancelled drags do not leave a
  body attached. A drag whose body is removed or whose sandbox is re-initialised is cancelled with the same release.
- **Rate:** at most `DRAG_STREAM_HZ_MAX = 120` commands per second per drag, which is the UI
  frame rate ceiling at 120 Hz. At lower frame rates it is one per frame.

### 3.2 Apply an impulse (one command)

- **Gesture:** `Shift` held with a press on a dynamic body starts an impulse preview instead of a
  drag (`interactions/input-mapping.md` §3.4). The preview is an arrow from the press point to the
  pointer.
- **Impulse value:**

```
drag_m      = pointer_world - press_world                    // metres, on the drag plane
impulse     = body.mass * drag_m / IMPULSE_TIME_CONSTANT_S    // kg * m / s = N * s
IMPULSE_TIME_CONSTANT_S = 0.25
|impulse| is clamped to IMPULSE_MAX_NS = 10000.0 N * s;       // the preview shows the clamp
```

  `body.mass` is the PHY body's mass (`PhysicalMaterial` derived mass, PHY). A zero-mass body
  cannot be impulsed; the preview is not shown and no command is issued.
- **Commit:** one `sim.apply_impulse { body, impulse, at: Some(press_world), at_step }` on release
  (PHY `ApplyImpulseArgs`). No undo (PHY).
- **Errors:** `err:sim.body_not_dynamic` on release is shown as a notification and the preview is
  discarded.

### 3.3 Collision and force visualisation

Collision and force overlays read sandbox state (`overlays-inspection.md` §6.3, §6.4). The
viewport does not step the simulation. Stepping is `sim.step`, `sim.play` and `sim.pause` (PHY).

### 3.4 Move a kinematic collider (preview, then one command)

- **Enabled only** for colliders of kinematic bodies in an initialised sandbox. A press on a static or dynamic
  collider does nothing and issues no command. Brief section 11 requires that users can move colliders; AC-UI-512.3
  (`requirements.md`) checks the preview-then-release rule and the kinematic-only rule, and TEST-UI-645 verifies it.
- **Hit test:** `HitKind::PhysicsCollider` (`commands.md` §1) at the pointer, nearest by depth.
- **Preview:** the collider gizmo (a translate gizmo of §4, on the collider's frame) drags the collider on the §2.2
  drag plane. The preview is the pending transform, drawn over the collider's wireframe (`overlays-inspection.md`
  §6.3). It issues no command.
- **Commit:** on release, one `sim.move_collider { collider: ColliderId, transform, at_step }` with the final transform, the `ColliderId { instance, collider }` of the hit passed unchanged (REQ-PHY-068; PHY
  `cmd:sim.move_collider`, "Set a kinematic collider's transform").
- **Cancel:** Esc discards the preview and issues no command.
- **Errors:** `err:sim.collider_not_kinematic` on release (a collider whose body changed kind during the drag) is
  shown as a notification and the preview is discarded.
- **Rate:** not streamed (ADR-0995). The collider follows the pointer through the preview, and the sandbox takes its
  new transform on release.

## 4. Transform gizmos

### 4.1 Gizmo targets and modes

### type:GizmoSettings

- **Owner:** UI

```rust
pub struct GizmoSettings {
    pub snap: bool,           // default ViewportPrefs.gizmo_snap (true)
    pub mode: GizmoMode,      // default Translate
    pub space: GizmoSpace,    // default World
}
pub enum GizmoMode { Translate, Rotate, Scale }
pub enum GizmoSpace { World, Object }

pub enum GizmoAttachment {
    Single(ManipulationTarget),    // one node, bone, key light, scene object (point and spot lights included), pixel selection, guide or collider
    Multi(Vec<ManipulationTarget>),// the selection (selection.items), all same kind (§4.6 Transaction)
    None,
}
```

- The gizmo shows for the selected target when `Gizmos` overlay is on. It is attached to the
  `selection.items` of the active document by the total mapping of `gizmo-attachment.md` (one row per `SelectionTarget` variant): one spatial target gives `Single`; several targets
  of the same `ManipulationTarget` kind give `Multi`; mixed kinds, or spatial and non-spatial items together, give `None` and the status line shows
  `ViewportWarning::GizmoMixedSelection` (`Gizmo: mixed selection`); items that are all non-spatial (layers, frames, palette entries) give `None` and no warning.
- The gizmo pivot is the centre of the attached bounds (`Multi`) or the target's origin
  (`Single`). Its orientation is the world axes in `World` space and the target's rotation in
  `Object` space. Bones use the bone-local frame of `contracts.md` §7.2.
- **Pixel selections** have Translate only (DEF-UI-R7-608). No rotate or scale command exists for a pixel selection in ASE, so for a `PixelSelection` target the Rotate
  and Scale modes are shown disabled with the reason `Pixel selection: translate only`, in the mode keys and in the toolbar, and no handle of those modes
  is drawn. They are not hidden.
- `GizmoSettings` is part of `ViewportState` (`viewport/state.md` §1.1), which is UI-layer state. Gizmo mode is a
  `ui` setting: switching mode is not undoable.

### 4.2 Geometry in screen points

All sizes are logical points at display scale 1.0 and are multiplied by the UI scale factor
(`scale_factor(UiScale)` of `accessibility/ui-scaling.md` §1: the UI scale percent over 100, in `[0.75, 2.0]`) when drawn, rounded as `ui-scaling.md` §5 rule 1 states.

| Element | Visual size | Hit area (pointer) | Touch hit area | Notes |
|---|---|---|---|---|
| Axis shaft | length `GIZMO_AXIS_LEN_PT = 72`, width `2` | half-width `5` points along its length `[6, 72]` | at least `32` by `32` points | three axes X, Y, Z |
| Axis arrowhead | `10` long, `8` wide | included in the shaft hit area, extended by `4` points | included | |
| Plane handle | square `18` by `18` at offset `(22, 22)` from pivot along the two axes | `24` by `24` | at least `32` by `32` | XY, YZ, XZ |
| Centre handle | circle radius `6` | radius `10` | square of `32` points | free move in the drag plane |
| Rotation ring | radius `72` | band of `10` points around the ring | band of `32` points | one ring per axis in Rotate mode |
| Scale handle | square `8` by `8` at axis end | `16` by `16` | at least `32` by `32` | Scale mode |
| Joint ring (bone) | radius `28`, thickness `10` | thickness `10` | thickness `32` | §2.1 |
| IK end effector | square `10` | `10` by `10` | `32` by `32` | §2.2 |
| IK pole | diamond `10` | `10` by `10` | `32` by `32` | §2.2 |
| Ruler strip | `16` thick | `16` thick | `32` thick | `overlays-inspection.md` §3.1 |
| Guide | 1 px line | `8` points either side | `32` points either side | §3.2 |

Axis colours (`accessibility/colour-blind.md` §2): X `#D55E00`, Y light bluish green (the light variant of `#009E73`, `accessibility/colour-blind.md` §2.1), Z `#0072B2`. Each axis
also carries its letter drawn next to the arrowhead, so the axis is identified without colour.

Touch: every hit area is enlarged to at least `TOUCH_HIT_MIN_PT = 32` points in each dimension
(Touch and Pen input, `interactions/input-mapping.md` §4.4). This minimum is not scaled by the UI scale (ADR-0982).
The table's touch column is the rule for every handle of this file.

### 4.3 Hit testing order

1. Centre handle, then plane handles, then axis shafts in the order X, Y, Z, then rings in order
   X, Y, Z, then scale handles.
2. The first handle whose hit area contains the pointer is hot (hover, `interactions/state-machines.md` §8).
   A tie is broken by the earlier entry in the order above.
3. A pointer over a handle of the gizmo has priority over canvas hit testing (`interactions/state-machines.md` §5).

### type:GizmoHandle

- **Owner:** UI

The handles of the gizmo in the order of the hit-testing rule above: the centre handle, the plane handles, the axis shafts, the rotation rings
and the scale handles. The axis shaft and its arrowhead are one handle.

```rust
pub enum GizmoAxis { X, Y, Z }
pub enum GizmoPlane { XY, YZ, XZ }
pub enum GizmoHandle {
    Centre,
    Plane(GizmoPlane),
    Axis(GizmoAxis),
    Ring(GizmoAxis),
    Scale(GizmoAxis),
}
```

### 4.4 Snapping

| Mode | Snap rule when `snap == true` and `Ctrl` is not held at the move |
|---|---|
| Translate, Object-space node | world displacement snapped to the lattice `1 / pixels_per_metre` metres along each moved axis |
| Translate, sprite pixel selection (`mask.move`) | integer canonical pixels; displacement rounded half to even |
| Rotate | angle snapped to `GIZMO_ROT_SNAP_RAD = pi/12` (15 degrees) |
| Scale | factor snapped to the additive grid `1 + k * GIZMO_SCALE_SNAP` for integer `k`, with `GIZMO_SCALE_SNAP = 0.125` |

- Scale snapping (DEF-UI-R1-530): `k = round_half_even((f - 1) / 0.125)` and the snapped factor is
  `1 + k * 0.125`, so the factors are 0.875, 1.0, 1.125, 1.25, and each further step. A factor below `0.125` is clamped to `0.125`.
- `Ctrl` held at the move disables snapping for that move (fine movement, consistent with the
  pixel editor Move rule of `editor/pixel-editor/shortcuts/index.md` §5.2).
- `Shift` held at the move constrains a Translate drag to the axis or plane of the grabbed handle.
  Shift during a Rotate drag does nothing.
- The snapped value is the value committed. The preview shows the snapped value and the numeric
  readout (§4.5).

### 4.5 Numeric readout

During a drag the gizmo shows a readout box beside the pointer with the delta in the unit of the
target: canonical pixels for pixel selections, metres (3 decimals) for nodes and scene objects,
degrees (1 decimal) for rotation, and a factor (3 decimals) for scale. The readout is the same
text the MCP tool reports for the committed value (automation consistency).

### 4.6 Commands per gizmo mode

| Target | Command on release | Undo |
|---|---|---|
| `StoredNode` | `node.set_transform` (DATA) with the new `Transform` | one undo step |
| `GeneratedNode` | `cmd:override.entry_set` (or `cmd:override.entry_add`) with a transform entry (EDIT, `editor/non-destructive/overrides-commands.md`) | one undo step (EDIT) |
| Bone | `pose.set_bone` (RIG) | none (session) |
| Scene object | `scene.object_update` (ENV) | per ENV |
| Key light (`KeyLight`) | `cmd:artdir.set_light` (ART, the key light of `ArtDirection.light`; contract issue CI-UI-14) | per ART |
| Point or spot light (`SceneObject`) | `scene.object_update` (ENV), the scene object of kind `SceneObjectKind::Light` (rulings-r1 R9.1) | per ENV |
| Pixel selection | `mask.move` (ASE) with `dx`, `dy` | one undo step |
| Guide | `guide.move` (ASE) | one undo step |
| Physics collider | `sim.move_collider` (PHY), see §3.4 | none (session) |

- **Multi release (DEF-UI-R1-508).** A release with `GizmoAttachment::Multi` of `N` targets issues **exactly one**
  `Command::Transaction` (contracts.md §4). The transaction holds one command per target, in the order of
  `selection.items`, each built from the final preview value of that target by the same function that built the
  preview. Each command's precondition is the expected revision of its target (`interactions/state-machines.md` §3.1).
  - Atomicity: the first error aborts the transaction and the whole transaction returns that error with the index of
    the failing command (contracts.md §4). No target changes.
  - Undo: the transaction is one undo entry (ADR-0855) and undoing it restores every target.
  - Test: AC-UI-516.5 (TEST-UI-554) releases a 5-target Multi gizmo and checks that exactly one transaction reaches
    `transition`, that it holds five commands, and that one undo restores all five.
  - **Generated and stored nodes (DEF-UI-R1-507).** The gizmo of a `GeneratedNode` commits an EDIT transform override
    and the gizmo of a `StoredNode` commits `node.set_transform`; AC-UI-516.4 checks one drag of each kind.

### 4.7 Gizmo errors

- A release whose command returns an error discards the preview and shows the error as a
  notification (`Effect::Notify`, contracts.md §5). The target is unchanged.
- A target that is removed while the gizmo is attached is detached on the next transition that
  removes it (no error). The gizmo shows `None` and the status is unchanged.

## 5. Multiple synchronized views

### type:SyncGroup

- **Owner:** UI

```rust
pub struct SyncGroupId(pub u16);           // 1..=SYNC_GROUPS_MAX

pub struct SyncGroup {
    pub id: SyncGroupId,
    pub members: OrdSet<PanelId>,           // 2..=SYNC_GROUP_MEMBERS_MAX
    pub shared: SyncFields,
}

pub struct SyncFields { pub target: bool, pub display_zoom: bool, pub view: bool }
```

- **Allocation (DEF-UI-R1-533).** `SyncGroupId` is supplied by the caller of `cmd:viewport.sync_set`. The UI shell's
  group menu proposes the lowest id in `1..=SYNC_GROUPS_MAX` that no group uses. A value outside that range, or a new
  group when `SYNC_GROUPS_MAX` groups already exist, is refused (`err:viewport.sync_group_missing`). The groups are
  stored in `UiState.sync_groups: OrdMap<SyncGroupId, SyncGroup>` (contract issue CI-UI-16 in `_interfaces.md`).
- A synchronized group shares `target` (camera target), `display_zoom`, and `view` as selected in
  `SyncFields`; sharing `view` copies `camera.projection` and `perspective_active` (ADR-0073). Defaults: `target` and `display_zoom` true, `view` false (a front and a
  dimetric view of one object are usually wanted side by side).
- Changing a shared field in one member changes the same field in every member in the same
  transition. The change is one transition, so it is atomic and undoable state is unaffected (the
  viewports are `ui`).
- Membership changes: `viewport.sync_set` adds or removes a member. Adding a view to a group copies
  the group's shared fields to it. Removing the last other member dissolves the group.
- A `ViewportState` in a group still has its own `preview`, `overlays`, `inspect`, `isolation`,
  `perspective` and `pixel_probe`. Those are not shared.
- A pan or zoom in a member is applied to every member's camera by the same rule (`viewport/state.md` §3.3 and §4.1),
  using each member's own viewport size for the view centre.

## 6. Side-by-side revision comparison

### type:CompareState

- **Owner:** UI

```rust
pub struct CompareState {
    pub left: RevisionRef,       // PER revision or Current
    pub right: RevisionRef,
    pub mode: CompareMode,
    pub divider: f64,            // [0.0, 1.0] fraction of the canvas width of the left pane (Split mode); clamped
    pub alpha_256: u16,          // Blend mode weight of the left side in 1/256 units, 0..=256 (0: right only, 256: left only); clamped; §6.1
}

pub enum RevisionRef {
    Current,                     // the document's head on the open branch
    Revision(RevisionId),        // PER RevisionId
}

pub enum CompareMode {
    Split,                       // left pixels left of the divider, right pixels right of it
    Blend,                       // alpha blend of left over right
    Difference,                  // per-pixel difference of encoded values, see §6.1
}
```

### 6.1 Rendering

- Each side is rendered canonically from its revision: a `JobKind::CanonicalRender` job (rulings-r1 R2.7; ARCH `JobKind`, contracts.md §14)
  over the `RenderRequest` built from the revision's document snapshot (PER provides the snapshot) with the viewport
  camera of §1.4.1. Compare views are always canonical; the GPU preview is not used for compare (`contracts.md` §13).
- Split: the divider is a vertical line of `2` logical points, hit area `10` points (touch `32`). Dragging the
  divider is a preview until release (ADR-0995 for the non-body rule), and then `cmd:viewport.compare_set` with the final
  `divider` (`interactions/state-machines.md` G-26). The left pane shows the left revision for
  `x < divider * canvas_width`, the right pane for the rest.
- Blend (DEF-UI-R7-594): the weight is an integer. The payload of `cmd:viewport.compare_set` carries `alpha_256`. A surface that accepts a real `alpha` in `[0.0, 1.0]` (the MCP tool, the CLI,
  the blend slider) quantises it once, at that command boundary, to `alpha_256 = round_half_even(alpha * 256)` clamped to `0..=256`, and the stored value and every later
  computation use `alpha_256` only. With
  `w = alpha_256`, each encoded 8-bit channel is `t = (256 - w) * right + w * left` (at most `256 * 255 = 65280`, so every intermediate fits in 32 bits,
  ADR-0016), `q = t >> 8`, `rem = t & 255`, and `out = q + 1` when `rem > 128` or when `rem == 128` and `q` is odd, otherwise `out = q`. The GPU and the
  canonical path evaluate this one integer rule, so the display equals the canonical value bit for bit; the canonical value is computed by the canonical
  renderer and never read back from GPU output. The split column of Split mode is `round_half_even(divider * width)`, an integer computed once on the CPU
  before any pixel is drawn.
- Difference: `diff = |left - right|` per channel of encoded values. Each pixel class has its own non-colour cue
  (`accessibility/colour-blind.md` §5):
  - `diff > 0` in colour channels: vermillion `#D55E00` at alpha 1.0 with a dot at the centre of each 4 by 4 physical-pixel
    block (1 physical pixel dot). The dot is the non-colour cue.
  - differing in alpha only: vermillion with the diagonal hatch of 4 physical pixels on, 4 off.
  - equal pixels: the right revision at 25 percent opacity.

### 6.2 Difference counting

The status line reports the number of differing canonical pixels, computed by a REN job (`JobKind::PixelDiffCount`
with input `type:PixelDiffInput` built from the two `RenderOutput` colour buffers and output `type:PixelDiffOutput`, whose
`differing` field is the count; `rendering/commands.md` §1) and displayed as `N pixels differ`
(`ViewportWarning::PixelsDiffer { count }`) once the job completes. The count is exact (integer). It is never shown as
a percentage of an estimated area.

- **Counter (ADR-1070).** The unit of `PixelDiffCount` is one pixel of the two `RenderOutput` buffers compared: a pixel
  position counts once when its encoded colour (all four channels) differs between the two buffers, and the status count
  is the sum of those units. The job does not count channel differences separately.
- **Step bound.** Each job step compares at most `2^20` units (`1 048 576` pixel positions), so the job is split into
  resumable steps of at most that size (`contracts.md` §14). The same counter value is the `count` of
  `ViewportWarning::PixelsDiffer`, the value the status line shows; no other counter exists in this area.

### 6.3 Limits and errors

- `RevisionRef::Revision` that does not exist: `err:viewport.compare_revision_not_found`.
- Both sides identical revisions: allowed; the status shows `0 pixels differ`.
- A compare view whose two renders have different canvas sizes: the smaller canvas is padded with
  transparent pixels at the bottom and right, and the status line shows `ViewportWarning::CanvasSizeChanged`
  (`Canvas size changed`).
- `divider` and `alpha` (before quantisation) outside their ranges are clamped, not refused.
- Compare mode hides the gizmo and disables manipulation handles (`overlays-inspection.md` §1).

## 7. Camera controls for Perspective

- Orbit: middle-button drag without Shift, or a primary-button drag on empty canvas (the drag table of `interactions/input-mapping.md` §3.2 is the one binding). In `Perspective` view the
  canvas drawing tools are disabled (there is no canonical canvas to draw on), so the primary
  button orbits instead of painting (`interactions/input-mapping.md` §3.5). Yaw changes by
  `dyaw = dx_pt * ORBIT_RAD_PER_PT`, pitch by `dpitch = dy_pt * ORBIT_RAD_PER_PT`,
  `ORBIT_RAD_PER_PT = 0.01`. Pitch is clamped to `[-pi/2 + 0.01, pi/2 - 0.01]`. The yaw result is wrapped by
  `wrap_pi` (`viewport/state.md` §5).
- Orbit is a preview until release (ADR-0995): one `cmd:viewport.set_perspective` with the final camera on release
  (`interactions/state-machines.md` G-27).
- Dolly (DEF-UI-R11-584): in a Perspective view the wheel (every `WheelBehaviour`) and Ctrl+wheel dolly and never change the display zoom;
  `distance *= exp(-0.1 * steps)`, clamped to `[PERSPECTIVE_DISTANCE_MIN_M, PERSPECTIVE_DISTANCE_MAX_M]`. Each notch is one `cmd:viewport.set_perspective`.
  A pinch dollies as one gesture: the preview distance is `start / product of factors` and one `cmd:viewport.set_perspective` is issued at the pinch end
  (`interactions/input-mapping.md` §4.1, G-35). Orthographic views zoom instead (G-03, G-05, G-21, G-22).
- Keyboard orbit and dolly (DEF-UI-R7-588): with the canvas cursor off, `Arrow` orbits by `ORBIT_KEY_RAD = pi / 36` radians (5 degrees) per press,
  `Shift+Arrow` by `8 * ORBIT_KEY_RAD` (40 degrees), and `Ctrl+Arrow Up/Down` dollies by the same
  `exp(-0.1)` step (`interactions/input-mapping.md` §3.5). Left and Right change yaw by `-ORBIT_KEY_RAD` and `+ORBIT_KEY_RAD`, Up and Down change pitch by
  `+ORBIT_KEY_RAD` and `-ORBIT_KEY_RAD`, with the clamp and wrap above. Each press is one `cmd:viewport.set_perspective`.
- Constants of this file: `ORBIT_RAD_PER_PT = 0.01` (radians per logical point of a pointer drag), `ORBIT_KEY_RAD = pi / 36` (radians per key press), `JOINT_RING_PT`,
  `JOINT_SNAP_RAD`, `GIZMO_ROT_SNAP_RAD`, `GIZMO_SCALE_SNAP`, `POLE_MIN_OFFSET_M`, `IK_HANDLE_PT`, `IMPULSE_TIME_CONSTANT_S`, `IMPULSE_MAX_NS`, `DRAG_STREAM_HZ_MAX` as stated where used.
- Pan in perspective: middle-button drag with Shift, Space with a primary drag, or two-finger drag on touch. The pivot moves in
  the view plane by `dx_pt * distance / viewport_height_pt * tan(fov/2) * 2`.
- Reset: `viewport.reset_perspective` restores `PerspectiveInspect::DEFAULT` with the pivot set to
  the bounds centre of the selection or the asset.
- Field of view is changed through `viewport.set_perspective` (`commands.md`) only; there is no
  drag gesture for it.

## 8. References

- Brief section 14 (joint manipulation, IK target manipulation, physics interaction, transformation gizmos,
  side-by-side revision comparisons) and section 11 (collider moves), `requirements/source-brief.md`.
- `rigging/commands.md` (`pose.set_bone`, `pose.set_ik_target`), `rigging/data-structures.md`
  (`IkTargetState`, `JointLimit`, `PoleTarget`).
- `physics/commands.md` (`cmd:sim.drag_attachment`, `cmd:sim.drag_release`, `cmd:sim.apply_impulse`, `cmd:sim.move_collider`) and `physics/sandbox-control.md` §2 (`BodyId`, `AnchorRef`, `ColliderId`).
- `data-model/commands-node.md` (`node.set_transform`), `environments/commands-scene.md` (`scene.object_update`).
- `editor/non-destructive/overrides-commands.md` (`cmd:override.entry_set`, `cmd:override.entry_add`), ADR-0500, ADR-0502, ADR-0505, ADR-0206.
- `editor/pixel-editor/selection/commands.md` (`mask.move`), `editor/pixel-editor/structure/grid-guides.md`.
- `rendering/camera.md` §4 (snapping, pan), `rendering/projection.md` §2 (inverse map).
- ADR-0977 (streamed body drag), ADR-0995 (preview-then-release for pan and collider moves).
- Quaternion left and right multiplication: a rotation applied as `q * v` after `q' = r * q` rotates in the parent frame, a property of unit quaternion composition with no external source needed for this file.
