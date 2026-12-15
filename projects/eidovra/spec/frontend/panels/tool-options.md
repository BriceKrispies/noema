# Tool options

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-850 to REQ-UI-851. The tools, their settings and the symmetry are ASE's
session tool state (`qry:tool.list`, `qry:tool.state`, `cmd:tool.select`, `cmd:tool.set_settings`, `cmd:tool.set_symmetry`,
`cmd:tool.restore`); the active tool and `ToolSettings` by `ToolId` are session state (rulings-r1 R4.1). The brush settings the
pixel tools use are the brushes panel's (`brushes.md`). The registry row `ui:panel.tool_options` is in
`application-shell/panel-registry.md` §1.

## Tool options panel (`ui:panel.tool_options`)

Shows the settings of the active tool and the session symmetry, and writes them. The panel lists the tool's fields from
`qry:tool.state`; it does not hold tool settings of its own. Changing the active tool belongs to the tool bar; the panel
follows it. [checks: PC-C3-28, AC-UI-851.2, AC-UI-850.2]

### Layout (px)

```
+-- Tool options: Pencil ---------------------------------------------+ 24
| Mode        [ Normal v ]                                             | 24
| Opacity     [ 100 ] %                                                | 24
| Pixel-perfect   [x]   (applies only to 1 px Round or Square brushes) | 24
| Symmetry    [ off v ]   axis x at 16 px                             | 24
+-----------------------------------------------------------------------+
```

### Fields added by WG-6836

The panel lists the fields of the active tool; these are the fields that exist for the tools added or extended by ADR-1181 to ADR-1184. A field that the active tool does not read is hidden (States, "Setting not applicable"). [checks: PC-C3-29, AC-UI-851.1]

| Field label | Setting | Tools | Control |
|---|---|---|---|
| Corner Radius | `ToolSettings.corner_radius` (`u16`, pixels) | Rectangle, Filled rectangle, Rectangular marquee | numeric field, 0 to 65,535, step 1; holding `C` during a drag changes it (`editor/pixel-editor/tools/navigation-picking.md` section 5.3) |
| Fill | `ToolSettings.shape_filled` | Contour, Polygon | checkbox, on by default |
| Font | `TextSettings.font` | Text | choice among the fonts of the font port (`editor/pixel-editor/tools/text-tool.md` section 7) |
| Size | `TextSettings.size_px` | Text | numeric field, 1 to 512 |
| Bold, Italic, Antialias, Hinting, Ligatures | `TextSettings.bold`, `italic`, `antialias`, `hinting`, `ligatures` | Text | checkboxes |
| Fill | `TextSettings.fill_on` | Text | checkbox, on by default |
| Stroke | `TextSettings.stroke_on` | Text | checkbox, off by default |
| Stroke width | `TextSettings.stroke_width` | Text | numeric field, 1 to 64 pixels, shown while Stroke is on |

The Elliptical marquee and the Polygonal lasso have no field of their own: the selection mode (new, add, subtract, intersect) is the one of every selection tool. Each change is one `cmd:tool.set_settings` with the whole
settings value (REQ-UI-850); Text with neither Fill nor Stroke on is refused by that command (`err:tool.setting_out_of_range`), and the panel shows the error as `common.md` section 8 states. [checks: AC-UI-851.3, AC-UI-850.3]

### Data source

- `qry:tool.state` for the active tool, its settings and their values.
- `qry:tool.list` for the tools, used when the header names the active tool.

### Controls

| Control | Command |
|---|---|
| Tool setting fields | `cmd:tool.set_settings` with the whole settings value of the active tool |
| Symmetry (horizontal, vertical, right-diagonal and left-diagonal toggles, axis fields, Reset Symmetry to Center) | `cmd:tool.set_symmetry` with the new symmetry; a toggle changes only itself, and Reset Symmetry to Center sets both axes to `None` (REQ-ASE-870, AC-ASE-870.7) |
| Restore after a temporary switch | `cmd:tool.restore` (from the status line hint) |
[checks: AC-UI-850.1]

The tool itself is changed by `cmd:tool.select` from the tool bar; the panel sends it only for the "Select tool" action of its
header. [checks: AC-UI-2663.2, AC-UI-2663.3]

### Selection

None. Tool settings are session state, not a selection. [checks: AC-UI-850.4]

### States

| State | Text |
|---|---|
| No tool | "No tool is active." |
| Setting not applicable | The field is hidden for that tool, not disabled |
| Loading, error | As `common.md` §2 and §8 |
[checks: PC-C3-30]

### Context menu

Reset this tool's settings (a whole-value `cmd:tool.set_settings` with the defaults); Copy settings. [checks: AC-UI-2664.1, AC-UI-2664.2]

### Keyboard

Tab order follows the rows; Enter commits a field; the values commit on Enter or focus loss. [checks: AC-UI-2665.1, AC-UI-2665.2, AC-UI-2665.3]

### Accessibility

Each field is labelled with the setting's name and unit; the pixel-perfect note is part of the checkbox's description. [checks: AC-UI-2666.1, AC-UI-2666.2]

### Native and browser

Identical. [unchecked: see docs/prose-pilot-unchecked.md]

### REQ-UI-850 — Whole settings value per change
- **Statement:** Each committed change of a tool setting sends one `cmd:tool.set_settings` with the whole settings value of the active tool.
- **Priority:** must

#### AC-UI-850.1 — Envelope per change
- **Criterion:** Changing opacity to 80 sends one `cmd:tool.set_settings` whose settings hold opacity 80 and every other setting equal to its previous value, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [set_opacity(80)].
expect := [envelopes_sent == 1, envelope == cmd:tool.set_settings(settings(opacity(80), other_settings_equal_previous())), differences == 0].
```

#### AC-UI-850.2 — The panel holds no tool settings of its own
- **Criterion:** After 100 generated setting changes in the panel, the panel's local state holds no tool setting value, and the values shown equal those of `qry:tool.state` for the active tool, with zero differences. Fails when the panel stores a setting value apart from `qry:tool.state` or a shown value differs from it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "setting changes in the tool options panel"), active_tool("Pencil")].
do := [change_each_setting()].
expect := [panel_local_setting_values == 0, shown_values_equal_tool_state == true].
```

#### AC-UI-850.3 — Text with neither fill nor stroke is refused
- **Criterion:** For every Text settings value with `TextSettings.fill_on` and `TextSettings.stroke_on` both off, `cmd:tool.set_settings` returns `Err("tool.setting_out_of_range")`. Fails when such a value is accepted or refused with another code.

- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, text_tool_settings,
        holds((\+ text_fill_on(T)) and (\+ text_stroke_on(T))
              => command.result(cmd:tool.set_settings(T)) == Err("tool.setting_out_of_range"))).
evidence := exhaustive.
```

#### AC-UI-850.4 — The panel writes no selection
- **Criterion:** In 100 generated sessions of panel use, the selection items of the document are equal before and after every change in the panel, with zero differences. Fails when a panel change alters `selection.items`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions of tool options panel use")].
do := [use_panel_in_sequence()].
expect := [selection_items_after == selection_items_before].
```

### REQ-UI-851 — Follows the active tool
- **Statement:** The panel shows the settings of the tool that `qry:tool.state` reports as active, and changes its rows when the active tool changes, without sending a command.
- **Priority:** must

#### AC-UI-851.1 — Follow
- **Criterion:** After the active tool changes from Pencil to Eraser through the tool bar, the header reads "Eraser" and the rows are the Eraser settings, with zero envelopes sent by the panel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [active_tool("Pencil")].
do := [select_tool_in_bar("Eraser")].
expect := [header_text == "Eraser", rows == eraser_settings(), panel_envelopes == 0].
```

#### AC-UI-851.2 — The panel lists the fields of the active tool
- **Criterion:** For each active tool that the tool bar can select, the fields the panel lists equal the fields reported by `qry:tool.state` for that tool, with zero differences. Fails when a listed field is missing, extra or differs from the query.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "active tools selected from the tool bar in turn")].
do := [select_each_tool_in_turn()].
expect := [listed_fields_equal_qry_tool_state == true, field_differences == 0].
```

#### AC-UI-851.3 — Selection tools have no field of their own
- **Criterion:** With the Elliptical marquee or the Polygonal lasso active, the panel lists no field of its own, and the selection mode shown equals the selection mode shared by every selection tool. Fails when either tool lists a field or shows a mode that differs from the shared one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [active_tool("Elliptical marquee")].
do := [select_tool_in_bar("Polygonal lasso")].
expect := [fields_listed_for_both_tools == [], shown_mode_equals_shared_selection_mode == true].
```

#### AC-UI-851.4 — A field the active tool does not read is hidden, not disabled

- **Criterion:** For each tool of `qry:tool.list` and each setting field of the panel that the tool does not read, the field is hidden while that tool is active, and no such field is shown disabled. Fails when a field the tool does not read is shown disabled or is shown enabled.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.tool_options"), tools("qry:tool.list")].
do := [for_each(T, tools("qry:tool.list"), [select_tool_in_bar(T)])].
expect := [fields_not_read_hidden == true, fields_not_read_shown_disabled == 0].
```


### REQ-UI-2663 — Tool changes and Restore send only their named commands

- **Statement:** Tool changes reach the session only through `cmd:tool.select`, sent by the tool bar or by the Select tool action of the panel header, and Restore after a temporary switch sends `cmd:tool.restore`.
- **Priority:** must

#### AC-UI-2663.1 — Restore sends cmd:tool.restore

- **Criterion:** With a temporary tool switch active, the Restore control of the status line hint sends `cmd:tool.restore`. Fails when Restore sends a command other than `cmd:tool.restore` or sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [temporary_switch_active()].
do := [click("Restore")].
expect := [command_sent == "cmd:tool.restore"].
```

#### AC-UI-2663.2 — A tool bar change is followed by the panel without a command

- **Criterion:** Choosing a tool in the tool bar sends `cmd:tool.select`, the panel follows the new active tool, and the panel sends no command. Fails when the tool bar sends another command, the panel does not follow the tool, or the panel sends a command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [select_tool_in_bar("Eraser")].
expect := [command_sent_by_tool_bar == "cmd:tool.select", panel_active_tool == "Eraser", panel_commands_sent == 0].
```

#### AC-UI-2663.3 — Only the Select tool action of the header sends cmd:tool.select from the panel

- **Criterion:** The panel sends `cmd:tool.select` only for the Select tool action of its header: choosing that action sends one `cmd:tool.select`, and choosing each other panel control sends no `cmd:tool.select`. Fails when the Select tool action sends no `cmd:tool.select` or another panel control sends one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [click("Select tool", header), for_each(C, other_panel_controls, [click(C)])].
expect := [header_select_tool_envelopes == 1, other_controls_select_tool_envelopes == 0].
```

### REQ-UI-2664 — The context menu resets and copies the tool settings

- **Statement:** The panel's context menu resets the active tool's settings to their defaults with one whole-value `cmd:tool.set_settings`, and copies the settings.
- **Priority:** must

#### AC-UI-2664.1 — Reset this tool's settings sends the defaults as one whole value

- **Criterion:** Choosing Reset this tool's settings in the context menu sends one `cmd:tool.set_settings` whose whole settings value holds the defaults of the active tool. Fails when more than one envelope is sent, the value leaves out a setting, or the value holds anything other than the defaults.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [right_click("ui:panel.tool_options"), click("Reset this tool's settings")].
expect := [envelopes_sent == 1, envelope == cmd:tool.set_settings(settings(defaults_of_active_tool())), whole_settings_value == true].
```

#### AC-UI-2664.2 — Copy settings copies the settings shown

- **Criterion:** Choosing Copy settings in the context menu copies the settings of the active tool. Fails when the copied settings differ from the settings the panel shows.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [right_click("ui:panel.tool_options"), click("Copy settings")].
expect := [copied_settings == settings_shown_before_copy].
```

### REQ-UI-2665 — Keyboard in the tool options panel follows the rows and commits fields

- **Statement:** In the tool options panel, Tab moves focus through the rows in row order, Enter commits a field, and an edited field commits when it loses focus.
- **Priority:** must

#### AC-UI-2665.1 — Tab follows the row order

- **Criterion:** With the tool options panel focused, pressing Tab repeatedly moves focus through its rows in row order, from the first row to the last. Fails when focus moves to a row out of row order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil"), focus("ui:panel.tool_options")].
do := [for_each(i, rows("ui:panel.tool_options"), [key("Tab")])].
expect := [focus_sequence == rows("ui:panel.tool_options")].
```

#### AC-UI-2665.2 — Enter commits the edited field

- **Criterion:** With an edited tool setting field focused, pressing Enter commits the edited value. Fails when Enter leaves the edited value uncommitted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil"), field_focused("Opacity", edited_value)].
do := [key("Enter")].
expect := [field_value_committed == true, committed_value == edited_value].
```

#### AC-UI-2665.3 — An edited field commits when it loses focus

- **Criterion:** When an edited tool setting field loses focus, its edited value is committed. Fails when the edited value is not committed on focus loss.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil"), field_focused("Opacity", edited_value)].
do := [key("Tab")].
expect := [field_value_committed == true, committed_value == edited_value].
```

### REQ-UI-2666 — Panel fields carry their setting name, unit and pixel-perfect note

- **Statement:** Each field of the tool options panel has an accessible name made of the setting's name and unit, and the Pixel-perfect checkbox's accessible description carries its pixel-perfect note.
- **Priority:** must

#### AC-UI-2666.1 — Field names carry the setting name and unit

- **Criterion:** For every tool and every field of the tool options panel of that tool, the accessible name contains the setting's name and its unit (the empty unit of a field without one is contained in every name), for example `Opacity` and `%` for the Opacity field of the Pencil. Fails when a field's accessible name lacks its setting name or its unit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tools(qry_tool_list())].
do := [for_each(T, tools(), [select_tool_in_bar(T), for_each(F, fields_of_panel("ui:panel.tool_options"), [read_accessible_name(F)])])].
expect := [all(F, fields_of_panel("ui:panel.tool_options"), contains(accessible_name(F), setting_name(F)) and contains(accessible_name(F), unit_text(F))), contains(accessible_name(field("Opacity")), "%")].
```

#### AC-UI-2666.2 — The Pixel-perfect description carries its note

- **Criterion:** The accessible description of the Pixel-perfect checkbox contains its note, `applies only to 1 px Round or Square brushes`. Fails when the description does not contain that note.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Pencil")].
do := [read_accessible_description("Pixel-perfect")].
expect := [description_contains_pixel_perfect_note == true].
```

### REQ-UI-2667 — The panel shows the no-tool text and refused changes as the error line

- **Statement:** With no tool active the panel shows the text `No tool is active.`, and a setting change refused by `cmd:tool.set_settings` shows its error as the error line of `common.md` section 8.
- **Priority:** must

#### AC-UI-2667.1 — No tool is active text

- **Criterion:** With no tool active, the tool options panel shows the text `No tool is active.`. Fails when the panel shows any other text in its place.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [no_tool_active()].
do := [open_panel("ui:panel.tool_options")].
expect := [panel_text == "No tool is active."].
```

#### AC-UI-2667.2 — A refused Text setting shows its error line

- **Criterion:** With the Text tool active and Stroke off, switching Fill off is refused by `cmd:tool.set_settings` with `err:tool.setting_out_of_range`, and the panel shows one error line `tool.setting_out_of_range — <message>` in its error region, in the DS error colour, with a non-empty English message, as `common.md` section 8 states. Fails when the code differs, the line has another form, it is outside the error region, or it is not in the DS error colour.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [active_tool("Text"), text_stroke_on(false)].
do := [uncheck("Fill")].
expect := [refusal_code == "tool.setting_out_of_range", error_line_format == "<code> — <message>", error_line_region == "panel error region", error_line_colour == "DS error colour", error_message_non_empty == true].
```

### TEST-UI-850 — Settings envelope
- **Verifies:** AC-UI-850.1, AC-UI-850.2, AC-UI-850.3, AC-UI-850.4
- **Method:** ui-interaction

### TEST-UI-851 — Follow the tool
- **Verifies:** AC-UI-851.1, AC-UI-851.2, AC-UI-851.3, AC-UI-851.4
- **Method:** integration

### TEST-UI-2663 — Tool changes and Restore send their named commands

- **Verifies:** AC-UI-2663.1, AC-UI-2663.2, AC-UI-2663.3
- **Method:** ui-interaction

### TEST-UI-2664 — Context menu reset and copy

- **Verifies:** AC-UI-2664.1, AC-UI-2664.2
- **Method:** ui-interaction

### TEST-UI-2665 — Keyboard in the tool options panel

- **Verifies:** AC-UI-2665.1, AC-UI-2665.2, AC-UI-2665.3
- **Method:** ui-interaction

### TEST-UI-2666 — Field names and the pixel-perfect description

- **Verifies:** AC-UI-2666.1, AC-UI-2666.2
- **Method:** ui-interaction

### TEST-UI-2667 — No-tool text and refused-change error line

- **Verifies:** AC-UI-2667.1, AC-UI-2667.2
- **Method:** ui-interaction
