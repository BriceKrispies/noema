# Viewport tests

Owner: UI. One test per row of the verification table in `requirements.md`. Test identifiers are
`TEST-UI-5NN`, numbered with the requirement they support. Tests run in the stack gate (verification/), not per change.

The functional core of this area (viewport state, zoom, pan, fit, the probe, the manipulation value functions, the
selection commands and the interaction transition table) is authored as Noema definitions and emitted as Rust
(ADR-0015). Its `unit`, `property` and `exhaustive` tests are therefore agreement checks: the emitted Rust must give
the same results as Noema's reference machine on the stated inputs. Purity, totality and the absence of hidden state
are obligations of Noema's kernel, not tests of this file. The GPU-side tests compare exact integer output
(ADR-0016); no test here accepts a tolerance between GPU and canonical output.

### TEST-UI-500 — ViewportState defaults and field set
- **Verifies:** AC-UI-500.1, AC-UI-500.4
- **Method:** unit; 200 scripted panel rectangles for the layout-pass writer

### TEST-UI-501 — Viewport state isolation from documents
- **Verifies:** AC-UI-500.2
- **Method:** property: 1000 sequences of 20 commands, document hash and revision count

### TEST-UI-502 — Display step table
- **Verifies:** AC-UI-501.1
- **Method:** unit over the 68 entries and both clamps

### TEST-UI-503 — Anchor-preserving zoom
- **Verifies:** AC-UI-501.2
- **Method:** property: 10000 random triples

### TEST-UI-504 — Pixel-perfect edge alignment at scales 1.0 and 2.0
- **Verifies:** AC-UI-501.3, AC-UI-501.8
- **Method:** unit over the 64 integer levels on a 64 by 64 canvas, at both scales; the same edges, warnings and view size at u = 0.75, 1.00 and 1.50 for s = 1.0, 2.0 and 1.25

### TEST-UI-2229 — The window's Ctrl+wheel keeps the pointer's sprite pixel
- **Verifies:** AC-UI-501.9
- **Method:** property: 2000 random windows, sprites, zooms, pointer positions and Ctrl+wheel deltas through `app.wheel_state`; the canonical coordinate under the pointer before and after differs by less than `3 / z0 + 3 / z1`. The end-to-end scenario `ctrl-wheel-zoom` (`tools/eidovra-e2e/scenarios/ui/`) checks the same on the running application: hover a pixel, Ctrl+wheel in three notches and out three, the zoom label and the sprite pixel under the pointer

### TEST-UI-2696 — The blank sprite opens in Fit (WG-6975)
- **Verifies:** AC-UI-501.10, AC-UI-501.11
- **Method:** unit: the `Started` step leaves the viewport in Fit and the start-up document in `UiTransient.viewed`; the fit value of the 1308 by 729 body and a 64 x 64 sprite is 10.890625 and its level 10; a zoom action from Fit stores a scale. UI interaction: launch at 1920 by 1080, read the 64 x 64 sprite and the label `1000%`, press the pencil at the point (745, 230) and check that the pixel (10, 10) alone is coloured; the layout numbers are confirmed on that launch.

### TEST-UI-505 — Fit chooses largest pixel-perfect level
- **Verifies:** AC-UI-501.4
- **Method:** property: 5000 random boxes and viewports

### TEST-UI-506 — Fractional pan keeps depth and maps delta
- **Verifies:** AC-UI-502.1
- **Method:** property: 10000 random pans

### TEST-UI-507 — Canonical render independent of fractional pan
- **Verifies:** AC-UI-502.2
- **Method:** golden-image: 100 pans compared with snapped render

### TEST-UI-508 — View presets equal REN presets
- **Verifies:** AC-UI-503.1
- **Method:** unit

### TEST-UI-509 — Degenerate custom projection refused
- **Verifies:** AC-UI-503.2
- **Method:** unit over 20 generated degenerate projections

### TEST-UI-510 — Perspective does not change canonical bytes
- **Verifies:** AC-UI-504.1
- **Method:** golden-image on a 20-asset document

### TEST-UI-511 — Perspective field validation
- **Verifies:** AC-UI-504.2
- **Method:** property: 1000 random values

### TEST-UI-512 — Perspective status label
- **Verifies:** AC-UI-504.3
- **Method:** ui-interaction over the four view states of the status model

### TEST-UI-513 — Grid visibility threshold
- **Verifies:** AC-UI-505.1, AC-UI-505.3
- **Method:** unit over 1000 random zoom and scale pairs; the same decision at u = 0.75, 1.00 and 1.50

### TEST-UI-514 — Grid lines on canonical boundaries
- **Verifies:** AC-UI-505.2
- **Method:** golden-image over 500 generated grids

### TEST-UI-515 — Ruler tick spacing
- **Verifies:** AC-UI-506.1
- **Method:** unit over 2000 zoom values

### TEST-UI-516 — Ruler strips outside canvas
- **Verifies:** AC-UI-506.2
- **Method:** golden-image over 100 layouts

### TEST-UI-517 — Guide created by ruler drag
- **Verifies:** AC-UI-506.3
- **Method:** ui-interaction over 200 scripted drags

### TEST-UI-518 — Depth ramp monotone and bounded
- **Verifies:** AC-UI-507.1
- **Method:** property over 1000 random covered pixels

### TEST-UI-519 — Inspection modes leave canonical bytes unchanged
- **Verifies:** AC-UI-507.2
- **Method:** golden-image over 100 mode switches

### TEST-UI-520 — Depth ramp readable without colour
- **Verifies:** AC-UI-507.3
- **Method:** human-visual on the golden sheet of the depth scene, rubric of the AC

### TEST-UI-521 — Isolation leaves layer properties unchanged
- **Verifies:** AC-UI-508.1
- **Method:** unit over 500 random isolation sets

### TEST-UI-522 — Isolation drops deleted layers silently
- **Verifies:** AC-UI-508.2
- **Method:** unit over 100 random deletions

### TEST-UI-523 — Pixel readout equals canonical values
- **Verifies:** AC-UI-509.1
- **Method:** golden-image: 2000 probes on 10 golden renders

### TEST-UI-524 — Readout refresh coalescing
- **Verifies:** AC-UI-509.2
- **Method:** ui-interaction: 200 moves per frame over 100 frames, counts the inspect queries

### TEST-UI-525 — Force arrow length formula
- **Verifies:** AC-UI-510.1
- **Method:** unit over 5000 random forces

### TEST-UI-526 — Collider state styles distinct
- **Verifies:** AC-UI-510.2
- **Method:** unit over the style table

### TEST-UI-527 — One RIG command per manipulation drag
- **Verifies:** AC-UI-511.1
- **Method:** ui-interaction: 300 drags with 50 samples each, counts commands

### TEST-UI-528 — Joint snap to 15 degrees
- **Verifies:** AC-UI-511.2, AC-UI-511.4
- **Method:** property over 1000 random Shift drags; scripted Shift press and release at random moves (AC-UI-511.4)

### TEST-UI-529 — Cancelled manipulation issues no command
- **Verifies:** AC-UI-511.3
- **Method:** ui-interaction over 200 cancelled drags

### TEST-UI-530 — Streamed drag rate bound
- **Verifies:** AC-UI-512.1
- **Method:** ui-interaction, 2 s at 120 Hz scripted frames against a running sandbox; counts the commands and checks that each `at_step` equals `state.step` at its application

### TEST-UI-531 — Impulse formula and clamp
- **Verifies:** AC-UI-512.2
- **Method:** property over 2000 random drags

### TEST-UI-532 — Light move is one command
- **Verifies:** AC-UI-513.1
- **Method:** ui-interaction over 100 key-light drags (`cmd:artdir.set_light`) and 100 point or spot light drags (`scene.object_update`); one command per drag, on release

### TEST-UI-533 — Preview switch leaves canonical bytes unchanged
- **Verifies:** AC-UI-513.2
- **Method:** golden-image over 50 toggles

### TEST-UI-534 — Orbit pitch and yaw bounds
- **Verifies:** AC-UI-514.1
- **Method:** property over 10000 orbit drags

### TEST-UI-535 — Dolly distance bounds
- **Verifies:** AC-UI-514.2
- **Method:** property over 10000 dolly steps

### TEST-UI-536 — Outline phase function
- **Verifies:** AC-UI-515.1
- **Method:** unit over 1000 random instants

### TEST-UI-537 — Outline two-colour dash golden
- **Verifies:** AC-UI-515.2
- **Method:** golden-image of a 3-pixel selection outline

### TEST-UI-538 — No redraw timer under reduced motion
- **Verifies:** AC-UI-515.3
- **Method:** ui-interaction over 10 seconds of scripted time

### TEST-UI-539 — Gizmo hit areas contain visuals
- **Verifies:** AC-UI-516.1
- **Method:** unit over every handle at scales 1.0 and 2.0

### TEST-UI-540 — Gizmo snap lattice and Ctrl bypass
- **Verifies:** AC-UI-516.2
- **Method:** property over 5000 random translate drags

### TEST-UI-541 — Touch hit area minimum
- **Verifies:** AC-UI-516.3
- **Method:** unit over all handles with touch input

### TEST-UI-542 — Synchronized fields change atomically
- **Verifies:** AC-UI-517.1
- **Method:** property over 500 actions in a group of 4

### TEST-UI-543 — Synchronized group member limit
- **Verifies:** AC-UI-517.2
- **Method:** unit

### TEST-UI-544 — Revision difference count exact
- **Verifies:** AC-UI-518.1
- **Method:** golden-image over 20 revision pairs with known differences

### TEST-UI-545 — Split divider partition
- **Verifies:** AC-UI-518.2
- **Method:** unit over 100 random dividers

### TEST-UI-546 — Gesture rows name a command
- **Verifies:** AC-UI-519.1, AC-UI-562.1
- **Method:** unit: test over the registry and the gesture table of interactions/input-mapping.md

### TEST-UI-547 — Query agrees with stored state
- **Verifies:** AC-UI-519.2
- **Method:** mcp-contract: 500 random commands then qry:viewport.get

### TEST-UI-548 — Zoom and target bounds hold
- **Verifies:** INV-UI-500
- **Method:** property over all viewport command sequences of TEST-UI-501

### TEST-UI-549 — Viewport state is not a canonical input
- **Verifies:** INV-UI-501
- **Method:** golden-image: change every field of the exclusion list of INV-UI-501 (including `perspective_active`, `perspective`, `ease` and `camera.display_zoom`) and compare canonical hashes (equal); change `camera.projection` between `Front` and `Dimetric2to1` and compare (different); set `perspective_active` with the projection unchanged and compare (equal)

### TEST-UI-550 — Single stored preview and view
- **Verifies:** INV-UI-502
- **Method:** mcp-contract: panel and query read the same stored value; the view kind of the panel and of `qry:viewport.get` is `view_kind` of that one state, and no stored field repeats it


### TEST-UI-551 — Unknown panel identifiers are refused
- **Verifies:** INV-UI-503
- **Method:** property: 1000 random panel identifiers, including identifiers of closed viewports; each viewport command and query returns `err:viewport.not_found` and `UiState` is byte-equal before and after

### TEST-UI-552 — Joint drag rotates about the view normal
- **Verifies:** AC-UI-511.6
- **Method:** property: 1000 random rest rotations and parent rotations; for each drag, `dot(d_new, n_w) == dot(d_old, n_w)` to 1e-12 with `rot_new = Quat::from_axis_angle(conj(P) * n_w, delta) * rot0`; plus the worked example of `viewport/manipulation.md` §2.1 (120 degrees from +X)

### TEST-UI-553 — Pole drag commits once and only the pole field
- **Verifies:** AC-UI-516.6
- **Method:** scripted: 40 pole drags; exactly one `pose.set_ik_target` per drag; only the `pole` field of `IkTargetState` differs from the base state `S0` of `manipulation.md` §2.2, written `Some(position)`; committed position equals the clamped position

### TEST-UI-554 — Multi gizmo release is one transaction
- **Verifies:** AC-UI-516.5, AC-UI-516.7
- **Method:** scripted: release a 5-target Multi gizmo; exactly one `Command::Transaction` with five commands reaches `transition`; one undo restores all five targets; the 21 SelectionTarget variants alone, in threes and mixed with a Node

### TEST-UI-555 — Binding chain to probe readout
- **Verifies:** AC-UI-500.3
- **Method:** integration: 200 random bindings on golden documents; the stored hash equals the hash of the output; `pixel_at` equals the `PixelInspection` of that output; closing the document clears the binding

### TEST-UI-556 — Uneven device widths at scales 1.25 and 1.50
- **Verifies:** AC-UI-501.6
- **Method:** unit: for each integer level 1..=64 at scales 1.25 and 1.50, the device edges of 64 canonical pixels are `floor(i * z * s)`; widths are `floor(z * s)` or `ceil(z * s)`; the committed level is z

### TEST-UI-557 — Pan sign and magnitude
- **Verifies:** AC-UI-502.3
- **Method:** unit: a 10-point rightward drag at display zoom 4 and an Arrow Right press; the target and the canonical content move as stated

### TEST-UI-558 — Keyboard-only probe readout
- **Verifies:** AC-UI-509.3
- **Method:** ui-interaction: 300 scripted cursor positions with the pointer outside the window, cursor on and off; the readout values and the query count are checked

### TEST-UI-559 — Non-colour cues of the added overlay categories
- **Verifies:** AC-UI-510.3
- **Method:** unit: the cue table of `accessibility/colour-blind.md` §7 and the overlay style table, over the five added `OverlayKind` variants; the colours of those variants are those of `accessibility/colour-blind.md` §2.2 (the same table, read once)

### TEST-UI-645 — Collider move is preview then one command
- **Verifies:** AC-UI-512.3
- **Method:** ui-interaction: 200 scripted collider drags on kinematic colliders; press on static and dynamic colliders; a kind change during the drag

### TEST-UI-646 — Generated and stored node drags commit to their own command
- **Verifies:** AC-UI-516.4
- **Method:** ui-interaction: 200 gizmo drags, 100 on a generated node and 100 on a stored node; the command name and count are checked

### TEST-UI-655 — Geometry edge colour rule
- **Verifies:** AC-UI-510.4
- **Method:** unit over 2000 random segments and buffers, the tie at 0.5, the empty-mean case and the three cache-key components

### TEST-UI-656 — Geometry vertex and normal visibility
- **Verifies:** AC-UI-510.5
- **Method:** unit over 1000 random display zoom, view kind and selection triples

### TEST-UI-657 — Bone and joint-limit drawing
- **Verifies:** AC-UI-510.6
- **Method:** unit over 500 random skeletons and poses; the ball ellipse is compared with the formula of `overlays-inspection.md` §6.2 in an orthographic and a Perspective view

### TEST-UI-658 — Compare blend integer rule
- **Verifies:** AC-UI-518.3
- **Method:** property over 100000 triples against the rule of `manipulation.md` §6.1; GPU and canonical bytes compared; the quantisation of 10000 real weights

### TEST-UI-659 — View kind is derived
- **Verifies:** AC-UI-503.3
- **Method:** property over 1000 states and 1000 command sequences of 50 `viewport.set_view` and `camera.set` commands

### TEST-UI-664 — Zoom ease is replayable state
- **Verifies:** AC-UI-501.7
- **Method:** unit: 200 scripted zoom and fit commands with `Tick` sequences; drawn values from `ViewportState.ease`; replay equality of `UiState`; no ease under reduced motion

### TEST-UI-665 — Refused hit-test inputs have one error code
- **Verifies:** AC-UI-519.3
- **Method:** unit over 200 refused `qry:viewport.hit_test` inputs and the `qry:viewport.pixel_at` coordinates

### TEST-UI-666 — IK and joint payloads are complete
- **Verifies:** AC-UI-511.5
- **Method:** ui-interaction: 300 end-effector drags compared with `S0` field by field; 300 joint drags with hinge and ball limits compared with `Evaluation.pose`
