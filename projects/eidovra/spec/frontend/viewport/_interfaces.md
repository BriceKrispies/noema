# Interfaces of the viewport area (UI: viewport, selection, manipulation)

Owner: UI. This file lists what the viewport area needs from other owners (Consumes), what it provides
(Provides), and the problems found in the contracts and in other areas (Contract issues). The
interaction and accessibility areas have their own `_interfaces.md`; identifiers defined there are listed
in those files.

## Consumes

| Owner | Identifier | What the viewport needs |
|---|---|---|
| ARCH | `Command::Viewport`, `Command::Selection`, `Command::Transaction`, `CommandEnvelope`, `Precondition` | Dispatch of `viewport.*`, `selection.*`, and transactions (architecture/commands.md §1) |
| ARCH | `SessionState.selection`, `SelectionKey`, `SelectionTarget` | the per-`(actor, document)` selection set and the target enum (ADR-0148, architecture/state-model.md §2.3); ARCH accepts every variant UI defines, including `Frame` and `Cel`, and there is no `Light` variant |
| ARCH | `Effect::Notify`, `Effect::Timer`, `TimerRequest`, `Effect::Job` | Error notifications, the outline phase timer (`viewport/overlays-inspection.md` §8.2), `render.canonical` jobs (contracts.md §5) |
| ARCH | `JobKind::CanonicalRender`, `JobKind::PixelDiffCount` | Compare renders and the exact pixel-difference count (`viewport/manipulation.md` §6) (cross-area need, ARCH job kinds) |
| ARCH | `DerivedStore` outline and edge-colour kinds | Outline geometry and edge colours keyed by content hash (`viewport/overlays-inspection.md` §6.1, §8.5) |
| ARCH | `DomainEvent` of removal and document close | Clearing of isolation, compare and selection items (`viewport/state.md` §1.2) |
| ARCH | `Tick` (contracts.md §8) | The only time source for the outline phase and key timing (DEF-UI-R1-520) |
| REN | `Camera`, `DisplayZoom`, `ZoomLevel`, `Projection`, `DEFAULT_PROJECTION`, `validate_projection` | Viewport camera and its validation (rendering/camera.md, projection.md) |
| REN | `PreviewMode`, `PixelInspection`, `DepthImage`, `NO_DEPTH`, `RenderBinding`, `RenderSource` | Preview state, pixel readout, and binding (rendering/commands.md §1, pipeline.md §2) |
| REN | `camera.set`, `camera.set_zoom`, `camera.pan`, `camera.snap_target`, `camera.reset`, `render.request_preview`, `render.canonical`, `qry:render.source_bounds`, `type:SourceBounds` | Camera changes, preview request, canonical render, and the content box of fit (`rendering/commands.md` §1 and §3) |
| REN | `qry:render.inspect_pixel`, `qry:render.cache_status`, `qry:camera.get` | Probe values, cache state, and the camera (rendering/commands.md §3) |
| REN | `type:PixelDiffInput`, `type:PixelDiffOutput` (job `JobKind::PixelDiffCount`) | Compare difference count (`rendering/commands.md` §1) |
| ART | `ArtDirection`, `ArtDirection.light`, `cmd:artdir.*`, `ShadingBands`, `pixels_per_metre` | Key light and its editing command (CI-UI-14); band count of the band ramp (`viewport/overlays-inspection.md` §3.3.3) |
| ASE | `Sprite`, `Layer`, `Frame`, `Cel`, `Grid`, `Guide`, `Orientation`, `ToolId`, `tool.select` | Document content shown and tools (editor/pixel-editor) |
| ASE | `grid.set`, `guide.create`, `guide.move`, `guide.delete`, `mask.move`, `mask.select_all`, `mask.deselect` | Commands named by manipulations and the grid |
| ASE | `Modifiers`, `KeyChord`, `KeyCode`, `Keymap`, `BindingKind`, `HoldRelease` | Keyboard and modifier types (editor/pixel-editor/shortcuts/index.md §2) |
| ASE | `RasterMask`, `RasterRect` | Pixel selection outline source (editor/pixel-editor/selection/state.md) |
| ASE | `StrokeSample`, `PointerButton` (Primary, Secondary) | Drawing-tool press mapping (editor/pixel-editor/tools/navigation-picking.md §4); CI-UI-06 |
| PER | `RevisionId`, revision snapshots, `Branch`, document-close event | Compare view and clearing rules (persistence/) |
| DATA | `Node`, `Asset`, `Transform`, `Id<T>`, `node.set_transform` | Node manipulation and hit results (data-model/commands-node.md) |
| EDIT | `cmd:override.entry_set`, `cmd:override.entry_add` | Commit of a generated node's transform (editor/non-destructive/overrides-commands.md) (DEF-UI-R1-507) |
| GEO | `Vec2`, `Vec3`, `Quat`, `Transform`, `Mesh2`, `Mesh3`, `Aabb3`, `Quat::from_axis_angle` | Geometry values and rotations (geometry/) |
| RIG | `Skeleton`, `Bone`, `BoneId`, `IkChain`, `IkTargetState`, `JointLimit`, `PoleTarget`, `pose.set_bone`, `pose.set_ik_target`, `pose.*` query | Joint and IK manipulation (rigging/commands.md, rigging/data-structures.md) |
| RIG | `qry:rig.evaluate` (`Evaluation.pose`, the clamped rotation of a dragged bone), `qry:pose.session`, `IkChain` from `qry:asset.get` | Preview and commit of joint and IK drags (`viewport/manipulation.md` §2.1 and §2.2) |
| RIG | `qry:pose.limit_status` (one violated flag per joint) | Violated joint limits drawn dashed (`viewport/overlays-inspection.md` §6.2) (cross-area need, CI-UI-18) |
| RIG | `Socket`, `ContactPoint` and their position queries | Sockets and contact points overlays (`viewport/overlays-inspection.md` §6.5) |
| PHY | `BodyId`, `AnchorRef`, `ColliderId` (`physics/sandbox-control.md` §2 and §2.1), `ForceField`, `SimState`, `SimRecording`, `PhysicalMaterial`, `cmd:sim.drag_attachment`, `cmd:sim.apply_impulse`, `cmd:sim.move_collider` | Physics overlays and interaction (physics/commands.md); body, anchor and collider identity |
| PHY | `qry:sim.state` (`SimStateSummary.step`) | `at_step` of every `sim.*` command the viewport sends is `state.step` (`viewport/manipulation.md` §1) |
| PHY | `cmd:sim.drag_release { anchor, at_step }` | Attachment release at the end or cancel of a body drag (`physics/commands.md`); `cmd:sim.release_forces` is not used |
| PHY | `physics/queries.md` anchors, constraints, `sim.field_sample` | Overlay data for constraints, anchors, and displacement (`viewport/overlays-inspection.md` §6.5) |
| ENV | `Scene`, `SceneObject`, `scene.object_update`, `scene.object_delete` | Scene object gizmo and delete (environments/commands-scene.md) |
| PLAT | `PointerSample`, `PointerKind`, `PointerDeviceId` | Device samples (platforms/types.md §5); eraser flag (CI-UI-02; DEF-PLAT-R1-501) |
| PLAT | `CapabilityId`, `CapabilityState`, `CapabilityReport`, `CAP-PLAT-SCREEN-READER` | Status warnings and capability rows (platforms/capability-matrix.md); CI-UI-04 |
| UI shell | `PanelGesture` (`application-shell/view-models.md` §6), the panel arm of `InteractionState` | `InteractionState::Panel { gesture }` of `interactions/state-machines.md` §1.2 |
| UI shell | `PanelId`, `UiState`, `UiState.viewports`, `UiState.sync_groups`, `UiState.outline_epochs`, `UiState.canvas_cursor`, `UiState.selection_primary`, `UiState.interaction`, `ViewportPrefs` inputs, `Preferences`, `DockTree`, `WorkspaceLayout` | Panel identity and state container (architecture/crate-graph.md, ADR-0901); CI-UI-09, CI-UI-11, CI-UI-16 |
| UI shell | `qry:ui.canvas_cursor` | Canvas cursor for the probe and MCP agents (CI-UI-09; DEF-UI-R1-514) |
| DS | Colour and size tokens of the overlays and handles | Rendering values, not identifiers (frontend/design-system/) |
| SEC | Capability checks for writes made through manipulation commands | Owner of the checks (security/) |

## Provides

| Identifier | Consumers |
|---|---|
| `ViewportState`, `ViewportBinding`, `ViewportPrefs`, `ViewKind`, `ViewChoice`, `view_kind`, `ViewEase`, `InspectMode`, `OverlayKind`, `OverlaySet`, `LayerIsolation`, `IsolationMode`, `PerspectiveInspect`, `ViewportStatus`, `ViewportWarning`, `WheelBehaviour` (state.md, overlays-inspection.md) | UI shell (panels), MCP |
| `ManipulationTarget`, `GizmoSettings`, `GizmoMode`, `GizmoSpace`, `GizmoAttachment`, `SyncGroup`, `SyncGroupId`, `SyncFields`, `CompareState`, `CompareMode`, `RevisionRef` (manipulation.md) | UI shell, MCP |
| `ZoomStep`, `ZoomAnchor`, `SetZoomArgs`, `ZoomRefusal`, `NumberValue`, `FitTarget`, `HitKind`, `HitCandidate`, `HitTarget`, `RulerAxis`, `ViewportError`, `ViewportLimit` (commands.md) | MCP error mapping, interactions |
| `cmd:viewport.*` (bind, set_view, set_zoom, pan, fit, set_overlays, set_overlay, set_inspect, isolate, set_pixel_probe, set_perspective, reset_perspective, set_gizmo, sync_set, compare_set) | MCP (generated tools), CLI, UI menus |
| `qry:viewport.get`, `qry:viewport.hit_test`, `qry:viewport.pixel_at` | MCP, interactions (hover), overlays |
| `err:viewport.*` codes (commands.md §4) | MCP error mapping, UI notifications |
| `DISPLAY_ZOOM_STEPS`, `ViewportPrefs` defaults, viewport limits (state.md §1.1) | interactions, tests, PERF |
| `CanvasDescription` (`type:CanvasDescription`, `accessibility/screen-readers.md` §2.1) | accessibility, UI shell, PLAT (AccessKit node) |

## Contract issues

Status after round 2 (integrator `integ-r2-ui-viewport`; the entries below keep their round-1 text for the record):

- Closed by rulings-r1: CI-UI-01 (R5.3, display zoom `[0.0625, 64.0]`), CI-UI-02 (R5.4 and R5.5, `PointerSample.eraser`),
  CI-UI-05 (R4.4, `SelectionTarget` of UI with `Frame` and `Cel`), CI-UI-06 and CI-UI-07 (R5.5, `StrokeSample` and `PointerKind`),
  CI-UI-14 (R5.9, the key light is `ArtDirection.light` read through ART's query).
- Closed by other owners' files: CI-UI-03 (`cmd:sim.drag_release` in `physics/commands.md`), CI-UI-09 (`qry:ui.canvas_cursor`
  in `application-shell/commands-queries.md`, `UiState.canvas_cursor`), CI-UI-11 and CI-UI-16 (`UiState.viewports`,
  `sync_groups`, `outline_epochs`, `selection_primary`, `Preferences.viewport` and `reduced_motion` in `application-shell/types.md`),
  CI-UI-18 (`qry:pose.limit_status` in `rigging/commands.md`), CI-UI-04 (`CAP-PLAT-SCREEN-READER` row in `platforms/capability-matrix.md`).
- Closed by REN (round 3): CI-UI-10 (`qry:render.inspect_pixel` takes the request hash, `rendering/commands.md` §3) and CI-UI-17
  (`qry:render.source_bounds`, `type:SourceBounds`, `type:PixelDiffInput`, `type:PixelDiffOutput`, cited by identifier in
  `viewport/state.md` §3.5 and `viewport/manipulation.md` §6.2).
- **Gesture state location (closed).** The viewport's interaction state is `UiState.interaction` (key `InteractionState`,
  default `Idle`, session-only, never persisted, cleared to `Idle` at application start): rulings-r1 R4.3 and ADR-0146
  item 2, `application-shell/types.md` §2, `interactions/state-machines.md` §1.3. Rulings-r1 R11.1 supersedes the `UiTransient` gesture placement of ADR-0956: the boundary keeps only raw platform
  handles (pointer capture tokens and IME composition handles), never a gesture state.
- **Selection location (closed, rulings-r1 R10.1).** The selection set is `SessionState` data per `(actor, document)`;
  `UiState.selection_primary` is presentation only. Panels read the set with `qry:selection.get`
  (`interactions/selection-commands.md` §1).

1. **CI-UI-01 — Display zoom range (closed).** The display zoom range is `[0.0625, 64.0]` (rulings-r1 R5.3), with the 68-entry
   `DISPLAY_ZOOM_STEPS` of `viewport/state.md` §3.2. ADR-0974 is amended by ADR-0146 items 1 and 7 (restated in `viewport/index.md`, section
   "Amendment to ADR-0974"). ADR-0414 still limits the export zoom `ZoomLevel` to 1..8.
2. **CI-UI-02 — Eraser end of the stylus (closed, DEF-UI-R7-605).** ASE's `InputDevice` table maps the stylus eraser end to
   Secondary (editor/pixel-editor/tools/navigation-picking.md §4). PLAT's `PointerSample` carries the field `eraser: bool`
   (rulings-r1 R5.5; `interactions/input-mapping.md` §2.3, REQ-UI-552), and this area reads that field. The earlier name `barrel_or_eraser`
   is withdrawn.
3. **CI-UI-03 — Attachment release for body drags (closed).** PHY provides `cmd:sim.drag_release { anchor, at_step }`
   (`physics/commands.md`). This area uses it as the release (`viewport/manipulation.md` §3.1,
   `interactions/state-machines.md` §3.3). The release is not `cmd:sim.release_forces`, which clears forces and does not
   touch the anchor target.
4. **CI-UI-04 — Browser screen reader capability.** The capability matrix (platforms/capability-matrix.md)
   has no row for a screen reader. This area needs `CAP-PLAT-SCREEN-READER` (browser: eframe
   `web_screen_reader`, `Degraded`; native: AccessKit, `Available` on Windows and macOS). PLAT must add
   the row (accessibility/screen-readers.md §1).
5. **CI-UI-05 — Frame and cel selection targets (closed).** `Frame` and `Cel` are variants of `SelectionTarget` defined in
   `interactions/selection-commands.md` §1, and ARCH accepts them as stored items of the per-`(actor, document)` set
   (ADR-0148 item 2).
6. **CI-UI-06 — Two `PointerSample` types (closed).** ASE's sample type is `StrokeSample`
   (`editor/pixel-editor/tools/navigation-picking.md` §4); `PointerSample` is PLAT's alone (`platforms/types.md` §5)
   (rulings-r1 R5.5). The active tool is `ToolState.active` (`editor/pixel-editor/colour.md` §3).
7. **CI-UI-07 — Two `InputDevice` enums (closed).** ASE uses PLAT's `PointerKind { Mouse, Touch, Pen, Trackpad }`
   (`editor/pixel-editor/tools/navigation-picking.md` §4, rulings-r1 R5.5); this area uses the same type.
8. **CI-UI-08 — `viewport.set_zoom` naming.** ASE's keymap names `viewport.set_zoom` for zoom keys
   (editor/pixel-editor/shortcuts/index.md §5.3). This area defines `cmd:viewport.set_zoom` with the stepping rules of
   `viewport/state.md` §3 and the same function as REN's `camera.set_zoom` for a Viewport target (commands.md §2).
   The implementation shares one function, `apply_display_zoom`.
9. **CI-UI-09 — Canvas-cursor state.** The keyboard canvas cursor is keyed by `PanelId`
   (accessibility/keyboard-focus.md §3.1). It is shell state, `UiState.canvas_cursor`, and it is read by the shell query
   `qry:ui.canvas_cursor`, which MCP agents and the pixel probe use (DEF-UI-R1-514). The shell owner adds the field and the
   query. The cursor is not part of `ViewportState`.
10. **CI-UI-10 — Pixel probe readout depends on the current request hash.** The request hash is derived, not stored:
    `viewport_request_hash(state, binding, art)` (`viewport/state.md` §1.4.1) is a pure function of the binding and the
    art direction, and the derived store indexes the `RenderOutput` by that hash. `ViewportStatus::Rendering` carries the
    hash of the request it waits for (`viewport/state.md` §1.1). REN must confirm that `qry:render.inspect_pixel` accepts
    this hash (rendering/commands.md §3).
11. **CI-UI-11 — Preferences and shell state.** `ViewportPrefs` (state.md §1.3) and the reduced-motion setting
    (`accessibility/reduced-motion.md` §1) must be fields of the shell's `Preferences`
    (application-shell/types.md §2): `viewport: ViewportPrefs` and `reduced_motion: Option<bool>`. The shell's `UiState`
    must also hold `viewports`, `interaction`, `sync_groups`, `outline_epochs` and the per-document `selection_primary`
    (DEF-UI-R1-515). The shell owner adds them.
12. **CI-UI-12 — Shell focus and scale types.** `FocusRegion`, `FocusState`, `UiScale` and the Escape order are
    defined by the UI shell (application-shell/types.md, focus-and-keyboard.md §6). This area consumes them and
    defines no focus or scale type. The scale range of `accessibility/ui-scaling.md` §2 (0.75 to 2.00) is a
    requirement on those values.
13. **CI-UI-13 — Overlay commands.** The shell's menus and the workspace specs name `cmd:viewport.set_overlay`
    (single flag), `cmd:viewport.set_overlays` (full set), `cmd:viewport.set_inspect`, `cmd:viewport.isolate`,
    `cmd:viewport.sync_set`, `cmd:viewport.compare_set`, `cmd:viewport.fit` and `cmd:viewport.set_zoom`. All are
    defined in `commands.md`. Workspace files that name a perspective toggle use `cmd:viewport.set_view` with
    `Perspective`.
14. **CI-UI-14 — Light editing and the key light.** The `light.*` commands were withdrawn by ADR-0417. The key light is
    `ArtDirection.light`, edited by ART's `cmd:artdir.*`. The light overlay (`viewport/overlays-inspection.md` §7) and the
    light gizmo commit through that command. The withdrawn light query is not used. ART or REN must confirm the light query that the
    overlay needs (ADR-0417 and rendering/commands.md).
15. **CI-UI-15 — Outline and edge caches.** The outline and edge-colour computations are derived, keyed by content hash,
    and stored in the `DerivedStore` (`viewport/overlays-inspection.md` §6.1, §8.5). ARCH must add the derived kinds.
16. **CI-UI-16 — Sync groups in UiState.** `SyncGroupId` values are allocated by the rule of `viewport/manipulation.md` §5.
    The groups are stored in `UiState.sync_groups`. The shell owner must accept the field (CI-UI-11).
17. **CI-UI-17 — Render source bounds and diff count (closed).** Fit reads `qry:render.source_bounds` (`type:SourceBounds`);
    the compare count is a `JobKind::PixelDiffCount` job with `type:PixelDiffInput` and `type:PixelDiffOutput`
    (`rendering/commands.md` §1; `viewport/state.md` §3.5, `viewport/manipulation.md` §6.2).
18. **CI-UI-18 — Joint limit status.** The violated flag of each joint limit is read from RIG's `qry:pose.limit_status`
    (`viewport/overlays-inspection.md` §6.2). RIG must provide it.

## Consumers of this area

- UI shell: `ViewportState` per panel, `ViewportPrefs` defaults, the canvas cursor query.
- MCP: `cmd:viewport.*`, `qry:viewport.*`, `cmd:selection.*`, `qry:selection.*` generated tools.
- Workspaces and panels (frontend/panels, frontend/workspaces): the viewport panel and the Properties inspector use
  `SelectionSet` and the viewport state.
- Tests and PERF: the input harness and the viewport limits.
