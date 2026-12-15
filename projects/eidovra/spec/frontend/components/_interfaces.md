# Interfaces of the component catalogue (UI)

## Provides

| Identifier | Kind | Used by |
|---|---|---|
| `ui:control.button`, `ui:control.icon_button`, `ui:control.checkbox`, `ui:control.radio`, `ui:control.dropdown`, `ui:control.text_field`, `ui:control.numeric_field`, `ui:control.slider`, `ui:control.curve`, `ui:control.timeline_cell`, `ui:control.tree`, `ui:control.table`, `ui:control.tabs`, `ui:control.splitter`, `ui:control.property_row`, `ui:control.colour_swatch`, `ui:control.colour_picker` | UI elements (catalogue in `index.md`) | every panel and workspace document |
| `type:ControlState` | type (`controls.md` section 1.1) | rendering of every control; owned by UI |
| `type:NumericField` | type (`numeric-and-curves.md` section 1.1) | property panels, colour picker; owned by UI |
| `REQ-UI-200` to `REQ-UI-222` (used numbers only), `INV-UI-200` to `INV-UI-202`, `TEST-UI-010` to `TEST-UI-023`, `AC-UI-*` | requirements, invariants, tests | verification |

## Consumes

| Owner | Identifier or item | What UI components need |
|---|---|---|
| DS | `type:ThemeTokens`, `type:ThemeColors`, `type:IconId`, `ui:icon.*` keys, `color.md`, `tokens.md`, `chrome.md` | all values and names; no literal values in components |
| DS | `ADR-0950`, `ADR-0952`, `ADR-0955` | egui mapping, the pointer-target exception for list rows, the no-switch decision |
| PXL, ANI, ENV, PER, EDIT, RIG (command owners) | the commands dispatched by each component (for example the property set commands, key commands, reorder and move commands, close and open commands) | a stable command identifier per action, with its `ExecutionMode` (contracts.md section 4) |
| PER | undo grouping of repeated key presses (`numeric-and-curves.md` section 1.4) | a rule that auto-repeat presses of the same field form one entry |
| PLAT | clipboard effect; pointer and keyboard event source; cursor shapes for resize handles | effects and events with logical coordinates |
| UI (shell, another frontend document) | popup layering, notification surface for command errors, modal confirmation for unsaved tab close | a host for popups and dialogs |
| UI (session) | selection state (`selection.*`) and layout state | storage for selection, sort and splitter positions |
| MCP and SEC | none; components are not MCP surfaces | none |

## Contract issues

1. **AccessKit role names (resolved in round 2).** Every role a component names is a variant of the
   accesskit 0.25.2 `Role` enum, the version egui 0.38.0 pins. The variants were checked on docs.rs
   (`enum.Role.html`) and are listed with their component sections in `frontend/design-system/egui-mapping.md`
   section 8.1. A component names a role only from that table. No closest-role mapping is permitted: a role
   that is not in the table is a deficiency against the component document that names it.
2. **Scroll and virtualised lists.** `structure.md` section 12 requires virtualisation of trees and
   tables but the egui 0.38.0 table and scroll-area helpers are not verified for this requirement. The
   UI owner confirms the mechanism; the requirement stays.
3. **Pointer target exception for list rows.** Recorded in ADR-0952 and `structure.md` section 1; if
   a later accessibility review rejects it, the change belongs to ADR-0952 and to DS REQ-DS-006 together.

## Decisions recorded here

- Components define no command identifiers. Every dispatch names an owner's command by its identifier.
- A switch control is not part of the catalogue (ADR-0955).
