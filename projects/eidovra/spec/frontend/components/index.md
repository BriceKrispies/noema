# Components (UI, component catalogue)

Area code `UI` for the component visual and interaction specification. Requirement numbers used here fall in the 200 to 299 range of area `UI`. The owner directory is `frontend/`; this directory holds the component
documents. Visual values come only from `../design-system/` (area `DS`), and component dimensions are
the named constants of section 6.1 below.

| File | Content |
|---|---|
| `controls.md` | Common rules, buttons, icon buttons, checkboxes and radio items, dropdowns, text fields, colour swatches and picker |
| `numeric-and-curves.md` | Numeric drag fields, sliders, curve widget, timeline cells |
| `structure.md` | Trees, tables, tab strip behaviour, splitters, property grid rows, focus and escape rules |
| `_interfaces.md` | Consumes, Provides, Contract issues |

## Catalogue

| Identifier | Component | File |
|---|---|---|
| see `ui:control.button` | Button | `controls.md` section 2 |
| see `ui:control.icon_button` | Icon button, plain and toggle | `controls.md` section 3 |
| see `ui:control.checkbox` | Checkbox | `controls.md` section 4 |
| see `ui:control.radio` | Radio item | `controls.md` section 4 |
| see `ui:control.dropdown` | Dropdown | `controls.md` section 5 |
| see `ui:control.text_field` | Text field | `controls.md` section 6 |
| see `ui:control.colour_swatch` | Colour swatch | `controls.md` section 8 |
| see `ui:control.colour_picker` | Colour picker popup | `controls.md` section 8 |
| see `ui:control.numeric_field` | Numeric drag field | `numeric-and-curves.md` section 1 |
| see `ui:control.slider` | Slider | `numeric-and-curves.md` section 2 |
| see `ui:control.curve` | Curve widget | `numeric-and-curves.md` section 3 |
| see `ui:control.timeline_cell` | Timeline cell | `numeric-and-curves.md` section 4 |
| see `ui:control.tree` | Tree | `structure.md` section 2 |
| see `ui:control.table` | Table | `structure.md` section 3 |
| see `ui:control.tabs` | Tab strip | `structure.md` section 4 |
| see `ui:control.splitter` | Splitter | `structure.md` section 5 |
| see `ui:control.property_row` | Property grid row | `structure.md` section 6 |

No switch control exists (`controls.md` section 4). Chrome elements (tooltip, menu, tab visuals,
scrollbar, inspector group, timeline visuals) are specified in `../design-system/chrome.md`.

## 1. Purpose

Defines, for every reusable interactive component of the application, its anatomy, dimensions,
states, keyboard behaviour, accessibility role and acceptance criteria, so that panels and workspace
specifications can compose them without choosing behaviour.

## 2. Scope

The seventeen components of the catalogue, the shared state model, the rules for focus, escape,
mixed values and errors. Panels, workspaces and the shell are documented elsewhere in `frontend/`.

## 3. Responsibilities

- Each component renders from its inputs and reports user intent as a dispatch request.
- Each component's state model, keyboard table and accessibility role are stated in its section.
- Each component's dimensions are the names of section 6.1 or of `../design-system/tokens.md`.
- Each component's state table lists every visual state of `ControlState` or of its own gesture
  states, with a stated "not applicable" and reason where a state does not occur.

## 4. Explicit non-responsibilities

- Components define no commands, queries or document types of their own. The view types of section 6
  (`Dispatch`, `ControlState`, `NumericField`) are not owner data; `CommandRef` is defined by
  `application-shell/types.md` section 2. Command namespaces
  belong to their owners (contracts.md section 9.1).
- Components do not persist anything. Layout, splitter positions, column widths and sort state are
  owned by the UI layout and preference owners.
- Rendering of pixel content (canvases, timeline thumbnails) is outside these components.

## 5. Dependencies

- `../design-system/tokens.md`, `color.md`, `icons.md`, `chrome.md`, `egui-mapping.md`
  (`DS`): values and names.
- Owners of commands dispatched by components (ASE, ANI, ENV, PER and others): named by the
  components' "dispatches" text; their identifiers are not defined here.
- Shell documents: the window, the dock and popup layering.

## 6. Data structures

`type:ControlState`, `type:NumericField` are defined in `controls.md` section 1.1 and
`numeric-and-curves.md` section 1.1. The dispatch types are defined here.

The command reference used by `Dispatch` is `CommandRef`, which the UI shell defines in
`frontend/application-shell/types.md` section 2 (the single definition, rulings-r1 R8). This document
references it and does not redefine it.

### type:Dispatch

- **Owner:** UI

```rust
pub struct Dispatch {
    pub command: CommandRef,         // the owner's command, by its identifier
    pub mode: ExecutionMode,         // ARCH, contracts.md section 4: Execute or DryRun
}
```

### 6.1 Component metrics

These named constants are the only definition of the component dimensions. Widget code uses the
names; the values are in this table only (REQ-DS-001). Dimensions in points at UI scale 1.0. Each is
multiplied by the UI scale when laid out (`tokens.md` section 5.3), except the icon masks.

| Constant | Value | Used in |
|---|---|---|
| `CHECKBOX_BOX_PT` | 14 x 14 | checkbox box (`controls.md` section 4) |
| `CHECKBOX_LABEL_GAP_PT` | 6 (`s`) | checkbox label gap |
| `BUTTON_MIN_W_PT` | 56 | button minimum width (section 2) |
| `BUTTON_LABEL_MAX_PT` | 200 | button label cap before truncation |
| `BUTTON_ICON_GAP_PT` | 4 (`xs`) | gap between a button's leading icon and label |
| `TEXT_FIELD_MIN_W_PT` | 64 | text field and numeric field minimum width |
| `TEXT_FIELD_PAD_PT` | 4 | text field and numeric field horizontal padding |
| `TEXT_MAX_CHARS` | 4096 | text field input cap |
| `SWATCH_PT` | 16 x 16 | colour swatch square |
| `SWATCH_CHECKER_PT` | 4 | checker cell under alpha colours |
| `SWATCH_LABEL_GAP_PT` | 6 (`s`) | swatch to label gap |
| `PICKER_W_PT` | 240 | colour picker popup width |
| `PICKER_PAD_PT` | 8 | colour picker popup padding |
| `PICKER_SV_W_PT` x `PICKER_SV_H_PT` | 224 x 160 | saturation-value square |
| `PICKER_BAR_W_PT` x `PICKER_BAR_H_PT` | 224 x 16 | hue and alpha bars |
| `PICKER_HEX_W_PT` | 96 | hex field width |
| `PICKER_CHANNEL_W_PT` | 64 | red, green, blue and alpha field width |
| `PICKER_CHANNEL_GAP_PT` | 6 | gap between channel fields |
| `DROPDOWN_MIN_W_PT` | 96 | dropdown minimum width |
| `DROPDOWN_MAX_W_PT` | 360 | dropdown popup maximum width |
| `DROPDOWN_VISIBLE_ROWS` | 12 | dropdown rows visible before scrolling |
| `ERROR_LINE_H_PT` | 16 | error message line (`controls.md` section 1.4) |
| `ERROR_GAP_PT` | 4 | error glyph to text gap |
| `SLIDER_HANDLE_W_PT` x `SLIDER_HANDLE_H_PT` | 8 x 16 | slider handle |
| `SLIDER_LEN_PT` | 120 | slider rail length (`egui_map.rs`, `egui-mapping.md` section 5.2) |
| `SLIDER_RAIL_PT` | 4 | slider rail height (`egui-mapping.md` section 5.2) |
| `CURVE_MIN_W_PT` x `CURVE_MIN_H_PT` | 160 x 96 | curve plot minimum |
| `CURVE_KEY_PT` | 6 | curve key square |
| `CURVE_TANGENT_PT` | 4 | curve tangent handle square |
| `CURVE_MAJOR_DIVS` | 4 | value-axis major divisions |
| `TIMELINE_CELL_W_PT` | 12 | timeline cell width at zoom 1 |
| `KEY_MARKER_PX` | 8 | timeline key marker width |
| `PROPERTY_LABEL_FRAC` | 0.40 | property label column share of the grid width |
| `PROPERTY_LABEL_MIN_PT` | 96 | property label column minimum |
| `TABLE_MIN_COL_PT` | 40 | table column minimum width |
| `TREE_LABEL_MIN_PT` | 96 | tree label minimum width |
| `SPLITTER_KEY_STEP_PT` | 8 (32 with Shift) | splitter keyboard step (keyboard step, not spacing) |
| `COLUMN_KEY_STEP_PT` | 8 (32 with Shift) | table column keyboard resize step |
| `DRAG_PREVIEW_MAX_ROWS` | 64 | drag preview image cap (`structure.md` section 12) |
| `VIRTUAL_OVERSCAN_ROWS` | 2 | rows laid out above and below the viewport |

Pointer hit rectangles are in `tokens.md` section 5.2, not here.

### 6.2 Gesture constants

One table of gesture thresholds. Each is an input to the component's gesture state (section 10);
none is a visual value.

| Constant | Value | Used in |
|---|---|---|
| `NUM_DRAG_START_PT` | 2 | numeric drag begins (`numeric-and-curves.md` section 1.2) |
| `REORDER_DRAG_START_PT` | 4 | tab and tree reorder begins (`structure.md` sections 2.5 and 4); equal to shell `DRAG_START_POINTS` |
| `TOOLTIP_REST_TOLERANCE_PT` | 4 | pointer movement that still counts as rest for a tooltip (`chrome.md` section 3) |
| `DOUBLE_CLICK_MS` | 400 | double-click on a tree label starts rename; equal to the shell value |
| `TYPEAHEAD_MS` | 500 | type-ahead window of dropdowns and trees (`controls.md` section 5, `structure.md` section 2.4) |

Time is never read from a wall clock inside a component. Every component input struct carries
`now_ms: u64`, supplied by the caller (the UI runtime, or the UI test clock in tests), and the
time-based rules compare against that value.

## 7. Public interfaces

A component is a function from its view input and the `ThemeTokens` value to an egui response and a
list of dispatch requests:

```rust
pub struct ComponentInput<'a, T> {
    pub view: T,                     // the component's view input
    pub tokens: &'a ThemeTokens,     // DS
    pub now_ms: u64,                 // explicit clock, section 6.2
    pub ui_scale: f64,               // tokens.md section 5.3
}
```

Each component emits zero or more `Dispatch` values per frame.

## 8. Functional transformations

Input events are translated to `Dispatch` values by the rules of each section. Layout is a function
of the view input, the token set, the UI scale and the input mode.

Gesture previews are not dispatches. A drag, a splitter move or a column resize holds its preview in
`UiState.interaction` (a `PanelGesture` variant of `application-shell/view-models.md` section 6: `ColourDrag`, `CurveDrag`, `TimelineKeyMove`, `TimelineRect`, `ColumnResize`, `RowDrag`, `FieldScrub` or `DockDrag`; rulings-r1 R11.1) and issues its release command, if any, once on release (view-models.md section 6.1).

## 9. Algorithms

- Numeric arithmetic and rounding: `numeric-and-curves.md` section 1.2 and section 14.
- Slider mapping: `numeric-and-curves.md` section 2.2.
- Colour picker HSV display: `controls.md` section 18.
- Splitter clamp: `structure.md` section 17.
- Tree flattening is the owner's; rendering uses visible-position indexing (`structure.md` section 11).

## 10. State transitions

Each component has the state of section 1.2 of `controls.md` (derived per frame) plus its own gesture
states: drag (idle, pending at `NUM_DRAG_START_PT`, dragging, released or cancelled) for numeric fields
and sliders; edit (idle, editing, committed or reverted) for text and numeric fields; open or closed
for dropdowns and popups; selection anchor for trees and tables. Gesture states are the only state a
component keeps between frames; they are stored in `UiState.interaction` (rulings-r1 R11.1), not in the component.
Transitions are driven by pointer and key events and by `now_ms`.

## 11. Mathematical semantics

Round half to even to `decimals`, clamp to `[min, max]`, HSV display conversion (`controls.md`
section 18), and the pixel layout rules of `../design-system/icons.md`.

## 12. Invariants

- INV-UI-200: no component reads or writes document state (`controls.md` section 10).
- INV-UI-201: no numeric value is non-finite (`numeric-and-curves.md` section 6).
- INV-UI-202: selection, expansion, sort, widths and split positions are not content (`structure.md`
  section 9).

## 13. Error behaviour

Input errors are displayed on the control (`controls.md` section 1.4). Dispatch failures are the
owner's errors, returned to the owner and shown by the shell. A component never panics on input.

Component errors are registered here. Each identifier is one variant of the UI component error enum
(owner UI), named by its code in CamelCase. The message is English text carried as data.

| Identifier | Message | Raised when |
|---|---|---|
| `err:ui.tooltip_missing` | "Icon button has no tooltip" | an icon button is constructed with an empty tooltip (`controls.md` section 3) |
| `err:ui.value_not_in_list` | "Value not in list" | a dropdown value is not one of its items (`controls.md` section 5) |
| `err:ui.number.invalid` | "Enter a number" | text edit input of a numeric field does not parse (`numeric-and-curves.md` section 1.5) |
| `err:ui.text.too_long` | "Too long" | text input exceeds `TEXT_MAX_CHARS` (`controls.md` section 12) |
| `err:ui.numeric.invalid_config` | "Numeric configuration is invalid" | `min > max`, a non-finite or non-positive step, or `decimals > 6` (`numeric-and-curves.md` section 1.1) |
| `err:ui.numeric.non_finite` | "Value is not finite" | an owner value or a drag result is NaN or infinite (`numeric-and-curves.md` sections 1.1 and 1.2) |

A diagnostic record for these errors is written by the UI boundary function
`eidovra-ui::diag::record(code, control_id)`. It is a boundary function, not an `Effect`, because a
component emits only dispatches (`controls.md` section 3).

## 14. Edge cases

Empty items, zero-width containers, min equal max, mixed selections, very long labels and text,
10 000 rows, one-tab strips. Each is stated in its section's edge-case list.

## 15. Resource constraints

Components allocate only per frame for layout and do not retain widget state except the gesture
states of section 10, which live in `UiState.interaction`. Popups are created on open and dropped on close.
Rows and curve samples are virtualised or cached as stated in `structure.md` section 12 and
`numeric-and-curves.md` section 9.

## 16. Platform considerations

Pointer, keyboard and clipboard behaviour differ only through the platform layer: clipboard goes
through the platform effect; Mod is Ctrl on Windows and Linux and Cmd on macOS (ADR-0497). Browser
tooltips are drawn by egui, not the browser. Touch input raises hit rectangles (`tokens.md` section
5.2).

## 17. Security considerations

Text input is data only and is never evaluated. Labels are rendered as plain text.

## 18. Interaction behaviour

Sections 1 to 7 of `controls.md`, sections 1 to 4 of `numeric-and-curves.md`, and sections 1 to 7
of `structure.md`. Focus order is the layout order of the surface.

## 19. Testing requirements

Test ids are in each file's section "Testing requirements": TEST-UI-010 to TEST-UI-023. The stack gate
runs them once per stack, not per component change (the workspace testing rule).

## 20. Acceptance criteria

The `AC-UI-2xx` headings of `controls.md` section 9, `numeric-and-curves.md` section 5 and
`structure.md` section 8.

## References

- WCAG 2.2, 2.1.1 Keyboard, 2.5.8 Target Size (Minimum), https://www.w3.org/TR/WCAG22/
- ARIA Authoring Practices Guide, keyboard interaction patterns for tree, grid, tabs, slider, combobox,
  https://www.w3.org/WAI/ARIA/apg/patterns/
- AccessKit 0.25.2 `Role` (role names verified), https://docs.rs/accesskit/latest/accesskit/enum.Role.html
- egui 0.38.0, https://docs.rs/egui/0.38.0/egui/
