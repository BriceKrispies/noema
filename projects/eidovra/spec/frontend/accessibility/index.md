# Accessibility subsystem

Area code: UI. Requirements REQ-UI-600 to REQ-UI-609, tests TEST-UI-610 to TEST-UI-628
(`requirements.md`). Files:

| File | Covers |
|---|---|
| `keyboard-focus.md` | Focus model, focus order, canvas keyboard cursor, region cycling, hierarchy keys, browser chord alternatives, command palette reach |
| `screen-readers.md` | Native accessibility tree (AccessKit), browser situation (verified), canvas description, labels, announcements |
| `colour-blind.md` | Non-colour cues rule, Okabe-Ito palette assignments, grid, selection, difference hatch, simulation test |
| `reduced-motion.md` | Resolution of the reduced-motion setting and the list of animations it disables |
| `ui-scaling.md` | UI scale range 75 to 200 percent, minimum sizes, reflow, viewport and handle scaling |
| `requirements.md` | REQ-UI-600 to REQ-UI-609, ACs, tests |
| `_interfaces.md` | Consumes and provides across areas, contract issues |

Terms:

- **Canvas cursor** (`term:canvas-cursor`): A keyboard-driven pixel position on the canvas that stands in for the pointer (`keyboard-focus.md` §3).
- **Non-colour cue** (`term:non-colour-cue`): A pattern, dash, width, shape or text label that carries the same information as a colour (`colour-blind.md` §1).

## 1. Purpose

Every function of the application is operable without a pointer, every control is named for assistive
technology, and no information depends on colour, motion or a precise pointer.

## 2. Scope

Keyboard, focus, screen reader output, colour use in overlays, reduced motion, UI scaling. Visual
tokens (colours, sizes) are set by the design system (`frontend/design-system/`); this area defines the
accessibility rules those tokens must meet.

## 3. Responsibilities

1. Make every command reachable from the keyboard (command palette at minimum).
2. Give every focus-capable control a visible focus ring and a defined order.
3. Expose the accessibility tree on native hosts and declare the browser situation.
4. Ensure overlays and handles are distinguishable in greyscale and under colour-vision deficiency.
5. Honour reduced motion and UI scale.

## 4. Explicit non-responsibilities

- Pixel content of the canvas is not exposed as an accessibility tree (it is described, not read pixel by pixel).
- Speech input and braille output are the assistive technology's job.
- Colour themes and tokens (DS).

## 5. Dependencies

UI shell (`DockTree`, focus regions, command palette), DS (tokens and focus ring spec), PLAT (AccessKit
adapter, browser capability rows), ARCH (command registry descriptions used as labels), viewport and
interactions (commands behind each control).

## 6. Data structures

`keyboard-focus.md` §1 (the shell's `FocusRegion` is consumed; `UiState.canvas_cursor` and `UiState.keyboard_modality`, §3.1 and §5); `screen-readers.md` §2 (`CanvasDescription`);
`reduced-motion.md` §1 (`ReducedMotion`); `ui-scaling.md` §1 (`scale_factor` of the shell's `UiScale`).

## 7. Public interfaces

Commands and queries of this area: none new. The accessibility preferences are `Preferences` keys
(UI shell). The command palette is `cmd:ui.palette_open` (UI, PXL shortcuts §5.3).

## 8. Functional transformations

Focus traversal (`keyboard-focus.md` §2), canvas cursor movement (§3), label derivation from command
descriptions (`screen-readers.md` §3), colour assignment (`colour-blind.md` §2), motion resolution
(`reduced-motion.md` §1), scale resolution (`ui-scaling.md` §1).

## 9. Algorithms

- Focus ordering: `keyboard-focus.md` §2.2.
- Canvas cursor clamp and raster conversion: `keyboard-focus.md` §3.1.
- Greyscale and CVD separation test: `colour-blind.md` §6.

## 10. State transitions

Focus state and canvas cursor state transitions in `keyboard-focus.md` §2, §3.1 and §4.4.

## 11. Mathematical semantics

- Relative luminance and contrast ratio per WCAG 2.2 definitions (`requirements.md` AC-UI-609.1).
- Colour difference for CVD separation: OKLab distance computed in `f64` (contracts.md §11).

## 12. Invariants

This area defines no invariant of its own beyond the acceptance criteria. The focus rule (exactly one
focused element per window) is AC-UI-601.2.

## 13. Error behaviour

A control whose command is unavailable is disabled and keeps focus order; it is announced as disabled.
Errors of commands are announced assertively (`screen-readers.md` §5).

## 14. Edge cases

- Focus in a closed panel: focus moves to the next region (`keyboard-focus.md` §2.3).
- Canvas cursor outside the canvas after a resize: clamped inside (§3.2).
- Scale 200 percent with a narrow panel: the panel scrolls, never clips focus (`ui-scaling.md` §3).
- Reduced motion switched on while an animation runs: the animation ends at its final state at once.

## 15. Resource constraints

No additional budgets. The screen reader description is regenerated only when the canvas description
inputs change (name, size, zoom, active tool). The throttle is `SR_DESCRIPTION_THROTTLE_MS = 250` of explicit
Tick time: the description is regenerated at most once per 250 ms between two `AppCommand::Tick { now }` values,
measured on `now` (contracts.md §8, rulings-r1 R2.5). It is not measured on a host clock, so a replayed command log
produces the same announcements. The throttle is a derived view input; it never writes state.

## 16. Platform considerations

Native: AccessKit via egui-winit on Windows (UI Automation) and macOS (NSAccessibility); Linux AT-SPI
through the same adapter (`screen-readers.md` §1). Browser: eframe web screen reader, declared Degraded
(`screen-readers.md` §4). Browser chord alternatives: `platforms/browser-host.md` §9.1.

## 17. Security considerations

Accessibility output exposes names and states only. Document contents are exposed only where the
visible UI already shows them. Accessibility APIs are not a route to change state: every action is a
command with the same checks as the pointer path.

## 18. Interaction behaviour

Keyboard-only interaction is specified in `keyboard-focus.md`; the pointer-equivalent rules are in
`interactions/input-mapping.md`.

## 19. Testing requirements

Tests TEST-UI-610 to TEST-UI-628 (`requirements.md` §5). Assistive technology checks are manual on
the reference machines of `verification/` and are recorded as human-visual or inspection results only
where no automated method exists; behaviour is tested automatically wherever possible.

## 20. Acceptance criteria

`AC-UI-6NN.n` entries of `requirements.md`.

## References

- W3C WCAG 2.2, https://www.w3.org/TR/WCAG22/ (2.1.1 keyboard, 2.4.3 focus order, 2.4.7 focus visible,
  1.4.1 use of colour, 1.4.3 and 1.4.11 contrast, 2.5.8 target size, 2.3.3 animation from interactions).
  Cited from the W3C document; not re-fetched in this specification pass.
- AccessKit, https://preview.accesskit.dev/ (cross-platform accessibility infrastructure).
- egui accessibility notes, https://github.com/emilk/egui/blob/main/docs/accessibility.md.
- eframe documentation, https://docs.rs/eframe/latest/eframe/ (feature `web_screen_reader`).
- egui PR 2294, https://github.com/emilk/egui/pull/2294 (AccessKit integration).
- Okabe and Ito, colour universal design palette, https://jfly.uni-koeln.de/color/ (cited from memory of the palette; the eight hex values in `colour-blind.md` §2 are the published values).
- ADRs: 0903, 0962, 0964, 0965, 0966, 0967, 0968.

## ADRs added in the UI review round 1 fix (accessibility)

- ADR-0988: viewport binding and derived request hash (probe readout depends on it).
- ADR-0996: overlay palette variants and cue rules (`colour-blind.md` §2 and §6).
- ADR-0997: duplicate-supersession record (status change of ADR-0983 to ADR-0985 pending with the decisions owner).
