# Interactions subsystem

Area code: UI. Namespace: `selection` (`cmd:selection.*`, `qry:selection.*`), and the input rules for
the `viewport` namespace. Requirements REQ-UI-550 to REQ-UI-562, invariants INV-UI-510 to INV-UI-512,
tests TEST-UI-546, TEST-UI-580 to TEST-UI-605 (`requirements.md`). Interfaces: `_interfaces.md`.

Files:

| File | Covers |
|---|---|
| `input-mapping.md` | `InputEvent`, the pipeline, mouse, wheel, keyboard and modifiers, stylus, trackpad, touch, the gesture registry (§5) |
| `state-machines.md` | `Interaction`, drag lifecycle, click versus drag, cancel, hit priority, latency budgets, coalescing, keyboard drag, hover |
| `canvas-drags.md` | `DragTarget`, `CanvasDrag`, the choice of drag, and the release command of each drag that starts on empty canvas |
| `selection-commands.md` | `SelectionMode`, `SelectionScope`, `SelectionSet`, `selection.*` commands and queries, invariants INV-UI-560 and INV-UI-561 |
| `requirements.md` | Requirements, ACs, invariants and tests |

Terms:

- **Gesture registry** (`term:gesture-registry`): The table of every state-changing gesture and the command it issues (`input-mapping.md` §5).
- **Object selection** (`term:object-selection`): The session set (per actor and document) of selected items of every kind of the `SelectionTarget` table, including nodes, layers, frames, cels, bones, scene objects and the key light (`selection-commands.md` §1); it is not the pixel selection of `mask.*`.

## 1. Purpose

Turn host input into commands and previews in one consistent way across mouse, keyboard, stylus,
trackpad and touch, on native and browser hosts, and define object selection.

## 2. Scope

Input from the boundary onwards: routing, interaction states, previews, cancel, latency, keyboard
drags, hover. The `selection.*` namespace. Excludes device access (PLAT), the keymap types (ASE), the
tool behaviour of drawing (ASE), and the manipulation semantics of each target (`viewport/manipulation.md`).

## 3. Responsibilities

1. Route each `InputEvent` to exactly one interaction (`state-machines.md` §5).
2. Produce previews and, at release, one command per manipulation (`state-machines.md` §3).
3. Cancel without commands (`state-machines.md` §4).
4. Keep object selection valid and bounded (`selection-commands.md` §4).
5. Keep every gesture registered (`input-mapping.md` §5).

## 4. Explicit non-responsibilities

- No device handling or pressure sampling rules beyond the ones PLAT declares.
- No key chord type definitions (ASE).
- No tool stroke rules (ASE `draw.*`).
- No persistence of interaction state (`Interaction` is transient).

## 5. Dependencies

ASE (`Modifiers`, `KeyChord`, `PointerButton` of the stroke model, tools), PLAT (`PointerSample`,
`PointerKind`, `PressureSource`, `CapabilityId`), ARCH (`SelectionState`, `SelectionTarget`,
`CommandEnvelope`, `Effect::Notify`, `Effect::Timer`), PER (revision precondition), viewport
(`ViewportState`, `viewport.*`), REN (`qry:render.inspect_pixel`), RIG, PHY, DATA, ENV (the commands
named in the gesture registry).

## 6. Data structures

`input-mapping.md` §1 (`InputEvent`, `PointerInput`, `KeyInput`, `ScrollInput`, `PinchInput`,
`TouchInput`, `UiButton`); `state-machines.md` §1 (`Interaction`, `PressedState`, `DragState`,
`Preview`, `ManipulationKind`, `KeyboardDragState`); `selection-commands.md` §1 (`SelectionMode`,
`SelectionScope`, `SelectionSet`).

## 7. Public interfaces

`cmd:selection.set`, `cmd:selection.clear`, `cmd:selection.select_all`, `cmd:selection.remove_missing`,
`qry:selection.get`, `qry:selection.contains` (`selection-commands.md`). Input is accepted only through the
boundary; there is no command for raw input.

## 8. Functional transformations

- Event to interaction: `state-machines.md` §2 table.
- Coalescing: `state-machines.md` §6.2.
- Modifier to constraint: `input-mapping.md` §3.1.
- Scroll to zoom or pan: `input-mapping.md` §2.2.
- Pinch to zoom: `input-mapping.md` §4.2.

## 9. Algorithms

- Threshold and tap classification: `state-machines.md` §3.2, `input-mapping.md` §4.4.
- Hit priority: `state-machines.md` §5.
- Hover hit test with coalescing: `state-machines.md` §8.
- Selection mode set operations: `selection-commands.md` §2.

## 10. State transitions

`state-machines.md` §2 (table), §4 (cancel), §7 (keyboard drag), §9 (event ordering within one frame).

## 11. Mathematical semantics

- Pinch factor composition: `z = clamp(z0 * product(factor), 0.0625, 64.0)`, quantised at gesture end (`input-mapping.md` §4.1).
- Trackpad zoom per scroll point: `factor = exp(-0.002 * dy)`.
- Drag distance: Euclidean in logical points.
- Impulse: `interactions` does not define it; `viewport/manipulation.md` §3.2 does.

## 12. Invariants

INV-UI-510 (selection items exist), INV-UI-511 (preview and commit agree), INV-UI-512 (primary is an item).

## 13. Error behaviour

Command errors are values (`selection-commands.md` §6, `viewport/commands.md` §4). Input that cannot be
routed is dropped and counted as `input.ignored` in Diagnostics. Non-finite input coordinates are
dropped at the boundary (`input-mapping.md` §1).

## 14. Edge cases

- Press with no target: background; clicks clear nothing.
- Key repeat on a hold binding: ignored (`input-mapping.md` §1).
- Second touch point during a drag: cancel then gesture (`state-machines.md` §4.2).
- Window focus lost mid-drag: cancel (`state-machines.md` §4.4).
- Selection of a target removed by another agent: removed automatically (INV-UI-560).
- Scroll with both Line and Pixel units in one frame: processed by unit, in arrival order.

## 15. Resource constraints

Coalesced hover: one query per frame. Pointer samples per frame: unbounded input is coalesced,
Down and Up are not dropped. `SELECTION_ITEMS_MAX` 4096 (`selection-commands.md` §1); `SCOPE_MAX` 65 536. Streamed commands at most 120 per second per drag.
Latency budgets: `state-machines.md` §9.

## 16. Platform considerations

Native events come from winit; browser events come from the DOM (`input-mapping.md` §8). Browser-reserved
chords are not bound; their alternatives are in `accessibility/keyboard-focus.md` §6.

## 17. Security considerations

Input carries no privileged authority: every effect of input is a command, and commands carry the
actor and the capability checks of SEC. Clipboard and file access by gesture use PLAT's user-gesture
rules (`platforms/browser-host.md`).

## 18. Interaction behaviour

This subsystem is the interaction behaviour. The keyboard-only equivalents are in
`accessibility/keyboard-focus.md`.

## 19. Testing requirements

TEST-UI-546 (registry check), TEST-UI-580 to TEST-UI-605 (`requirements.md` §5). Latency tests run in
the performance harness of `performance/`. No test runs per change.

## 20. Acceptance criteria

The `AC-UI-55N` and `AC-UI-56N` entries of `requirements.md`.

## References

- Brief section 14 (exact mouse, keyboard, stylus, trackpad and touch behaviour).
- W3C Pointer Events, https://www.w3.org/TR/pointerevents/ (pointer capture and pointercancel).
- MDN touch-action, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/touch-action.
- `editor/pixel-editor/shortcuts/index.md`, `editor/pixel-editor/tools/navigation-picking.md`, `platforms/capability-matrix.md`.
- ADRs 0903, 0905, 0963 and 0962 (this area's decisions).

## ADRs added in the UI review round 1 fix (interactions)

- ADR-0989: keyboard Enter model used by `state-machines.md` §7.2.
- ADR-0995: preview-then-release for camera pan and collider moves (`state-machines.md` §3.1).
- ADR-0997: duplicate-supersession record (status change of ADR-0983 to ADR-0985 pending with the decisions owner).
