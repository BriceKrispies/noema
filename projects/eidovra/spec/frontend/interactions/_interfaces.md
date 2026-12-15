# Interfaces of the interactions area (UI: input, state machines, selection)

Owner: UI. The viewport-level interfaces are in `viewport/_interfaces.md`; this file lists those that the
input and selection parts need.

## Consumes

| Owner | Identifier | What is needed |
|---|---|---|
| PLAT | `PointerSample`, `PointerKind`, `PressureSource`, `PointerDeviceId`, `CapabilityState` | Device samples and pressure (platforms/types.md §5) |
| PLAT | Pointer capture and cancel events, scroll units, pinch and touch events | Host event delivery (platforms/native-host.md §4, browser-host.md §8) |
| PLAT | Browser gesture defaults prevention and `touch-action` on the canvas | browser-host.md §8 |
| ASE | `Modifiers`, `KeyChord`, `KeyCode`, `Keymap`, `BindingKind`, `HoldRelease`, `BindingContext` | Keymap (editor/pixel-editor/shortcuts/index.md §2) |
| ASE | Temporary tools (Alt Eyedropper, Space Hand), tool constraints (Shift, Ctrl), stroke `PointerButton` | navigation-picking.md §5 |
| ASE | `tool.select`, `draw.*` commands, `layer.select_under_cursor` | Tool commands in the press path |
| ASE | `mask.select_all`, `mask.deselect`, `layer.select_all` | `Ctrl+A` and `Ctrl+D` routing (shortcuts §5.3) |
| ARCH | `SessionState.selection`, `SelectionKey` (`(ActorId, Id<Document>)`), `SELECTION_ITEMS_MAX`, `CommandEnvelope`, `UiState.interaction`, `UiState.selection_primary` | selection storage per actor and document (rulings-r1 R10.1, ADR-0148) and the shell fields of the interaction state and the primary item |
| ARCH | `Effect::Notify`, `Effect::Timer`, `Diagnostics` counters | notifications, tooltip and hover timers, `input.ignored` |
| ARCH | Command registry with descriptions | command palette and labels (accessibility) |
| PER | `RevisionId`, precondition of the open branch | optimistic precondition of release commands (state-machines §3.1) |
| UI shell | `PanelGesture`, `PanelId` (application-shell/view-models.md §6) | the payload of `InteractionState::Panel { gesture }` and of `InteractionEvent::PanelBegin` (state-machines.md §1.2) |
| viewport | `viewport.*`, REN `camera.*`, `qry:viewport.hit_test` | viewport targets (viewport/commands.md) |
| RIG, PHY, DATA, ENV, REN | Commands named in `input-mapping.md` §5 | release commands of manipulations |

## Provides

| Identifier | Consumers |
|---|---|
| `InputEvent`, `PointerInput`, `PointerPhase`, `UiButton`, `KeyInput`, `KeyPhase`, `ScrollInput`, `ScrollUnit`, `PinchInput`, `TouchInput` (input-mapping.md §1) | Boundary adapters (PLAT), UI shell |
| `InteractionState`, `PressInfo`, `DragInfo`, `GestureInfo`, `GestureKind`, `KeyArm`, `ManipulationKind`, `InteractionEvent`, `InteractionState::Panel` (state-machines.md §1 and §4.1; 7 states by 13 events, the one definition that application-shell/types.md and view-models.md cite) | UI shell, viewport |
| `SelectionTarget` (with its table of variants), `SelectionMode`, `SelectionScope`, `SelectionSet` (selection-commands.md §1) | UI shell, MCP, panels |
| `cmd:selection.set`, `cmd:selection.clear`, `cmd:selection.select_all`, `cmd:selection.remove_missing`, `qry:selection.get`, `qry:selection.contains`, `err:selection.*` codes | MCP, CLI, panels |
| Gesture registry (`input-mapping.md` §5) | Traceability test TEST-UI-546, MCP documentation |
| Thresholds and budgets (`state-machines.md` §8, §9; `input-mapping.md` §4.4, §6) | Tests, PERF |

## Contract issues

Contract issues CI-UI-02, CI-UI-03, CI-UI-05, CI-UI-06 and CI-UI-07 are stated in `viewport/_interfaces.md`
and apply here. The issues specific to input are:

1. **Keymap chord for the canvas cursor.** The keymap of ASE has no entry for `F8`; it is a shell focus rule
   (accessibility/keyboard-focus.md §4.4). The keymap loader must accept it as a `Global` binding that the
   shell owns. ASE and UI must agree on the binding context.
2. **Pointer phases.** PLAT delivers pointer samples without a phase (`PointerSample` has no Down/Up). The
   boundary must supply `PointerPhase` (interactions/input-mapping.md §1). PLAT must state this mapping.
