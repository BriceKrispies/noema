# Viewport subsystem

Area code: UI. Namespaces: `viewport` (`cmd:viewport.*`, `qry:viewport.*`). Requirements REQ-UI-500 to
REQ-UI-520, invariants INV-UI-500 to INV-UI-503, tests TEST-UI-500 to TEST-UI-559 and TEST-UI-645 to
TEST-UI-646 (`requirements.md`, `tests.md`). Companion subsystems: `interactions/` (input, drag lifecycle, `selection.*`) and
`accessibility/` (keyboard, screen readers, colour, motion, scaling). Interfaces: `_interfaces.md`.

Files:

| File | Covers |
|---|---|
| `state.md` | `ViewportState`, views, display zoom, pan, fit, perspective camera, status line |
| `overlays-inspection.md` | Overlay set and draw order, grid, rulers, guides, depth/part/band inspection, layer isolation, pixel readout, geometry, skeleton, collision and force overlays, lighting previews, marching ants |
| `manipulation.md` | Joint and IK manipulation, physics drag and impulse, transform gizmos, synchronized views, revision comparison, perspective camera controls |
| `commands.md` | `cmd:viewport.*`, `qry:viewport.*`, `err:viewport.*`, the `Canvas` keymap rows (`Delete`, keys `1` to `6`; keymap contexts of `application-shell/focus-and-keyboard.md` §4.1), the document field of the render and camera commands, MCP and CLI exposure |
| `gizmo-attachment.md` | the total mapping from `SelectionTarget` to `ManipulationTarget` and the rule for `GizmoAttachment` |
| `tiled-mode.md` | REQ-UI-520 (Tiled Mode display), AC-UI-520.1 and AC-UI-520.2, TEST-UI-562 |
| `requirements.md` | REQ-UI-500 to REQ-UI-519, ACs, invariants |
| `tests.md` | TEST-UI-500 to TEST-UI-559, TEST-UI-645, TEST-UI-646 |

Terms:

- **Pixel-perfect zoom** (`term:pixel-perfect-zoom`): A display zoom equal to an integer of the step table `DISPLAY_ZOOM_STEPS`, at which every canonical pixel covers a whole number of device pixels when the display scale is an integer.
- **Marching ants** (`term:marching-ants`): The two-colour dashed outline of a selection, whose dash phase advances with time (`overlays-inspection.md` §8).
- **Manipulation preview** (`term:manipulation-preview`): The transient UI value shown during a drag before release; it issues no command (`interactions/state-machines.md` §3).
- **Perspective inspection** (`term:perspective-inspection`): A viewport-only 3D view of volumetric geometry that produces no canonical pixels.

## 1. Purpose

The viewport is the interactive surface where pixel art, volumetric source geometry, skeletons,
physics and lighting are seen and edited. It shows canonical or GPU previews of REN renders, overlays
on top of them, and the manipulation handles that turn pointer drags into commands.

## 2. Scope

In scope: the viewport state, its zoom, pan and fit rules, orthographic and perspective views,
overlays and inspection modes, pixel readout, joint, IK, physics and gizmo manipulation, synchronized
views, revision comparison, the `viewport.*` commands and the viewport's queries.

Out of scope: the rendering pipeline and projection maths (REN), the drawing tools and their commands
(ASE), document commands for transforms, bones and lights (DATA, RIG, REN), the simulation (PHY),
panel docking (UI shell), the design tokens of the visual theme (DS), input device handling
(PLAT, `interactions/`).

## 3. Responsibilities

1. Hold one `ViewportState` per viewport panel and change it only through `viewport.*` commands and
   the REN `camera.*` commands for its camera.
2. Convert between screen points and canonical raster coordinates for drawing, hit testing and the pixel
   readout (`state.md` §3.3, §7).
3. Draw overlays in the fixed order of `overlays-inspection.md` §1.
4. Turn manipulations into previews and exactly one command per release (`manipulation.md`).
5. Keep canonical output independent of any viewport state (INV-UI-501).

## 4. Explicit non-responsibilities

- No canonical rendering, no export, no golden image is produced by the viewport (REN, EXP).
- No GPU output is ever read back into a domain value (contracts.md §13).
- No document mutation outside the commands the manipulation names.
- No keymap types (ASE owns `Keymap` and `KeyChord`).
- No platform device access (PLAT).

## 5. Dependencies

| Owner | Used |
|---|---|
| ARCH | `Command::Viewport`, `Command::Selection`, `SelectionState`, `SelectionTarget`, `CommandEnvelope`, `Effect::Notify`, `Effect::Timer`, `DomainEvent` |
| REN | `Camera`, `DisplayZoom`, `ZoomLevel`, `Projection`, `DEFAULT_PROJECTION`, `PreviewMode`, `PixelInspection`, `camera.*`, `render.*`, `qry:render.inspect_pixel` (REN has no `light` namespace, contracts.md §9.1 and rulings-r1 R9.1: the key light is edited by ART's `cmd:artdir.set_light`, CI-UI-14, and a point or spot light is a scene object edited by ENV's `scene.object_update`) |
| ASE | `Modifiers`, `KeyChord`, tools, `mask.*`, `guide.*`, `grid.set`, `layer` isolation, Sprite, Layer, Grid, Guide |
| PER | Revisions for comparison, document-close events |
| DATA | Node, Asset, Transform |
| GEO | Mesh2, Mesh3, Vec2, Vec3, Quat, Transform |
| RIG | Pose, IkChain, IkTargetState, JointLimit, `pose.*` |
| PHY | Body, Collider, ForceField, `sim.*` |
| ENV | Scene, SceneObject, `scene.object_update` |
| PLAT | `PointerSample`, `PointerKind`, `PressureSource`, `CapabilityId` |
| UI shell | `PanelId`, `UiState`, `Preferences`, `DockTree` |
| DS | Colour and size tokens (`design-system/`) |

## 6. Data structures

`state.md` §1.1 (`ViewportState`, `ViewportPrefs`, limits), §2 (`ViewKind`, `ViewChoice`, `view_kind`), §5
(`PerspectiveInspect`), §8 (`ViewportStatus`); `overlays-inspection.md` §1 (`OverlayKind`,
`OverlaySet`), §3.3 (`InspectMode`), §4 (`LayerIsolation`); `manipulation.md` §1
(`ManipulationTarget`), §4.1 (`GizmoSettings`, `GizmoAttachment`), §5 (`SyncGroup`), §6
(`CompareState`, `RevisionRef`); `commands.md` §1 (`ZoomStep`, `HitCandidate`, `ViewportError`).

## 7. Public interfaces

Commands and queries in `commands.md`. The viewport is also reached through the `selection.*`
namespace (`interactions/selection-commands.md`) and through REN `camera.*`/`render.*`.

## 8. Functional transformations

- Zoom about an anchor: `state.md` §3.3.
- Fit: `state.md` §3.5.
- Pan: `state.md` §4.
- Screen to raster (pixel probe): `state.md` §7.
- Drawing order and overlay geometry: `overlays-inspection.md` §1, §6.
- Manipulation value functions: `manipulation.md` §2.1, §2.2, §3.2, §4.4.

## 9. Algorithms

- `fit_display_zoom`: `state.md` §3.5.
- Zoom anchor: `state.md` §3.3.
- Tick spacing: `overlays-inspection.md` §3.1.
- Depth ramp: `overlays-inspection.md` §3.3.1.
- Outline boundary and phase: `overlays-inspection.md` §8.1, §8.2.
- Orbit and dolly: `manipulation.md` §7.
- Compare difference: `manipulation.md` §6.1.

## 10. State transitions

`commands.md` §2 defines each transition on `ViewportState`. The interaction transitions (drag,
press, release, cancel) are in `interactions/state-machines.md` §2.

## 11. Mathematical semantics

- Canonical raster coordinates are f64 in the viewport math and integer only for the snapped origin
  (`state.md` §3.3, REN `camera.md` §4.1).
- Perspective maths uses the trigonometric functions of contracts.md §10 (named `eidovra-math` there). Under ADR-0015 they are
  Noema definitions of the functional core (Noema WG-6582), and the names used in this area refer to those definitions (`state.md` §5).
- Snapping is round-half-even on the lattice (contracts.md §10 rule 7).
- Display zoom is an f64 in `[0.0625, 64.0]` (rulings-r1 R5.3) and never feeds a domain value.

## 12. Invariants

INV-UI-500 (zoom and target bounds), INV-UI-501 (canonical independence), INV-UI-502 (one stored
preview and view), defined in `requirements.md`. INV-UI-510 and INV-UI-512 are in
`interactions/`.

## 13. Error behaviour

Errors are the `err:viewport.*` codes of `commands.md` §4, returned as values. A manipulation whose
release command fails discards its preview and shows the error as a notification; no partial state
is left (`interactions/state-machines.md` §3.1). The viewport never panics on reachable input.

## 14. Edge cases

- Zero-size viewport: the view is not drawn and the status shows `Viewport hidden`; commands still
  succeed with `view_width`/`view_height` of at least 1.
- Pan into the target limit: clamped with `PanLimitReached` (`state.md` §4.3).
- Projection degenerate under a custom view: refused (`err:viewport.view_invalid`).
- Gizmo attached to a removed target: detached silently (`manipulation.md` §4.7).
- Perspective with an empty document: pivot is the origin.
- Compare with missing revision: `err:viewport.compare_revision_not_found`.
- Scale factor non-integral: the status warns `Scale not integral` (`state.md` §3.4).

## 15. Resource constraints

| Limit | Value | Source |
|---|---|---|
| Viewports | 8 | `state.md` §1.1 |
| Synchronized groups | 4, with 4 members each | `state.md` §1.1 |
| Isolated layers | 256 | `state.md` §1.1 |
| Guides drawn | 256 | `state.md` §1.1 |
| Outline vertices | 65 536 | `overlays-inspection.md` §8.5 |
| Hit candidates returned | 64 | `commands.md` §3 |
| Selection items | 4096 | `interactions/selection-commands.md` §1 (`SELECTION_ITEMS_MAX`) |
| Streamed commands | 120 per second per drag | `manipulation.md` §3.1 |
| Viewport canvas size (canonical) | 1 to 4096 per side | REN `camera.md` §1 |

Measured budgets (latency) are in `interactions/state-machines.md` §9.

## 16. Platform considerations

- Both hosts draw the viewport with the same overlay code; the GPU path is `eidovra-gpu` (REN) with the
  canonical fallback for features the capability matrix marks as absent (`platforms/capability-matrix.md`).
- Physical pixel rules depend on the platform scale factor `s` and never on the UI scale `u` (`state.md` §3.4).
- Pen pressure and trackpad gestures differ by host (`interactions/input-mapping.md` §4).
- Browser: `touch-action: none` on the canvas; Safari gesture events are prevented (`interactions/input-mapping.md` §4.2).

## 17. Security considerations

- The viewport holds no paths; document and revision references are ids (contracts.md §6.4).
- Overlay values from the sandbox and renders are display-only and cannot be written back except
  through the commands named in `manipulation.md`, which are subject to the same capability checks
  as their owners (SEC).
- The pixel readout and compare views show canonical data of documents the user can open; no data
  crosses projects.

## 18. Interaction behaviour

Specified in `interactions/`: input mapping (`input-mapping.md`), state machines and latency
(`state-machines.md`), selection (`selection-commands.md`). The viewport-specific behaviours are the
manipulation rules (`manipulation.md`) and overlay rules (`overlays-inspection.md`).

## 19. Testing requirements

Every requirement in `requirements.md` has a TEST in `tests.md` or in `interactions/requirements.md`.
Golden images are produced by the canonical renderer from the reference scenes (REN `testing.md`).
Subjective criteria (AC-UI-507.3) are paired with exact criteria in the same requirement.

## 20. Acceptance criteria

The acceptance criteria are the `AC-UI-5NN.n` entries of `requirements.md`. The area is accepted when
every AC has a passing test in the stack gate and the registry check TEST-UI-546 passes.

## References

- Brief section 14 (viewport), section 2 (non-negotiable requirements), `requirements/source-brief.md`.
- `rendering/camera.md`, `rendering/projection.md`, `rendering/commands.md`.
- `editor/pixel-editor/tools/navigation-picking.md`, `editor/pixel-editor/shortcuts/index.md`.
- W3C Pointer Events, https://www.w3.org/TR/pointerevents/ (pressure, pointercancel, capture).
- MDN touch-action, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/touch-action.
- egui accessibility notes, https://github.com/emilk/egui/blob/main/docs/accessibility.md.
- ADRs: 0004, 0414, 0415, 0416, 0901, 0960 to 0968.

## ADRs added in the UI review round 1 fix (viewport)

- ADR-0987: layer isolation is a presentation filter, not a canonical input.
- ADR-0988: the 64x figure was withdrawn in this record; its zoom bound is now the rulings-r1 R5.3 bound `[0.0625, 64.0]`
  (the rulings supersede the record for the bound, see the deficiency for the decisions owner). Viewport binding and the derived
  request hash are in ADR-0987.
- ADR-0989: keyboard Enter model (arm, commit on second Enter, keyboard tool click).
- ADR-0995: camera pan and collider moves are preview-then-release; body drag remains the only streamed manipulation (ADR-0977).
- ADR-0996: overlay palette variants and cue rules for colour-blind safety.
- ADR-0997: duplicate-supersession record for ADR-0983 to ADR-0985 (status change of those ADRs pending with the decisions owner).

## Amendment to ADR-0974

This section is the viewport's statement of the amendment that ADR-0146 items 1 and 7 record in `decisions/` (the UI
range of ADR numbers is full, so the record has an ARCH number; `decisions/README.md` lists it). ADR-0974 and the bound
of ADR-0988 are superseded on the points below by ADR-0146. Where ADR-0974 conflicts with this section, ADR-0146, this
section and `viewport/state.md` §3.2 and §3.5 govern, following rulings-r1 R5.3.

1. **Display range.** The display zoom of a viewport is bounded to `[0.0625, 64.0]`, not `[0.25, 16.0]`.
2. **Step table.** `DISPLAY_ZOOM_STEPS` has 68 entries: `0.0625`, `0.125`, `0.25`, `0.5`, then every integer from `1.0` to `64.0`
   (`viewport/state.md` §3.2). Every integer level `1..=64` is a pixel-perfect level. ADR-0974's 14-entry table is withdrawn.
3. **Fit rule.** Fit sets the display zoom to the largest entry of `DISPLAY_ZOOM_STEPS` not above the fit value
   `min(W / w, H / h)`: the largest integer level (capped at 64) when the fit value is `1.0` or more; below `1.0`, the largest
   of `0.0625`, `0.125`, `0.25` or `0.5` not above it; `0.0625` when none fits (`viewport/state.md` §3.5). The menu row
   `ui:menu.view.zoom_fit` in `frontend/application-shell/menus-file-edit-view-image-layer-select.md` states this same rule, and the
   viewport owner confirms it word for word.
4. **Unchanged.** The default display zoom of a new viewport stays 4, and the export zoom `ZoomLevel` stays `1..=8` (ADR-0414).
