# Menus: Tools, Window, Settings, Help

Owner: UI. Row format, predicates and generated-submenu rule: [menus-predicates.md](menus-predicates.md) §1, §2 and §6.
Headers are in [menus-file-edit-view-image-layer-select.md](menus-file-edit-view-image-layer-select.md) §0.

## 1. Tools

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.tools.tool` | Tool | submenu | — | `always` | — | Selects the active tool; rows are generated from the tool list. |
| `ui:menu.tools.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.tools.tool_settings` | Tool options… | `cmd:tool.set_settings` (form) | — | `always` | — | Sets the options of the active tool. |
| `ui:menu.tools.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.tools.brushes` | Brushes | `cmd:panel.open { panel: brushes, placement: Restore }` | — | `always` | — | Opens the brushes panel. |
| `ui:menu.tools.new_brush` | New custom brush… | `cmd:brush.create_custom` (form) | `Mod+B` | `mask_active` | — | Creates a custom brush from the selection. |
| `ui:menu.tools.delete_brush` | Delete brush | `cmd:brush.delete` | — | `always` | — | Deletes the active custom brush. |
| `ui:menu.tools.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.tools.swap_colors` | Swap foreground and background | `cmd:color.swap` | `X` | `always` | — | Exchanges the two colour picks. |
| `ui:menu.tools.reset_colors` | Reset colors | `cmd:color.reset` | `D` | `always` | — | Restores the default foreground and background colours. |
| `ui:menu.tools.palette_add` | Add palette entry… | `cmd:palette.add` (form) | — | `document_open` | — | Adds an entry to the sprite palette. |
| `ui:menu.tools.palette_sort` | Sort palette | `cmd:palette.sort` (form) | — | `document_open` | — | Sorts the sprite palette. |
| `ui:menu.tools.palette_library` | New palette library… | `cmd:palette.library_create` (form) | — | `project_open` | — | Creates a palette library in the project. |
| `ui:menu.tools.sep_4` | — | — | — | — | — | Separator. |
| `ui:menu.tools.new_material` | New material… | `cmd:material.create` (form) | — | `project_open` | — | Creates a material in the project library. |
| `ui:menu.tools.apply_preset` | Apply art direction preset… | `cmd:artdir.apply_preset` (form) | — | `project_open` | — | Applies a named art direction preset to the project. |
| `ui:menu.tools.set_projection` | Projection… | `cmd:artdir.set_projection` (form) | — | `project_open` | — | Sets the projection family and its parameters. |
| `ui:menu.tools.sep_5` | — | — | — | — | — | Separator. |
| `ui:menu.tools.agent_revoke_all` | Revoke all agent grants… | `cmd:permission.revoke_all { actor }` (actor chosen in agent access) | — | `mcp_connected` | — | Removes every explicit grant of the chosen agent's actor in one command; the agent's next call is refused with `err:permission.denied` (REQ-UI-141). |
| `ui:menu.tools.agent_revoke` | Revoke an agent grant… | `cmd:permission.revoke { actor, capability, scope }` (form: actor and exact grant chosen from `qry:permission.actor`) | — | `mcp_connected` | — | Removes one exact grant of the chosen agent's actor; the same control is the per-row Revoke of `ui:panel.agent_permissions` (panels/agent-permissions.md). The next call that needed that grant is refused with `err:permission.denied` (REQ-UI-141). |
| `ui:menu.tools.agent_access` | Agent access… | `cmd:ui.modal_open { kind: AgentAccess }` | — | `always` | — | Opens agent access: sessions and their grants. |

Tool identifiers named by other documents (DEF-UI-R1-400). Each row below is a tool of the generated tool list of `qry:tool.list` (ASE) and
selects with `cmd:tool.select { tool: <name> }`; the shell does not define the tool set.

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:tool.slice` | Slice | `cmd:tool.select { tool: slice }` | `Shift+C` | `document_open` | `ui:predicate.tool_active` | Drag then release creates a slice; with a frame selected, the drag replaces that frame's key (ASE slices.md). |
| `ui:tool.tile_draw` | Draw tiles | `cmd:tool.select { tool: tile_draw }` | — | `sprite_active` | `ui:predicate.tool_active` | Draw Tiles mode of a tilemap layer: pointer and paint bucket write tile references (ASE tilemaps/tilemap-edit.md). |
| `ui:tool.pencil` | Pencil | `cmd:tool.select { tool: pencil }` | `B` | `document_open` | `ui:predicate.tool_active` | Freehand single-pixel drawing with the active brush. |
| `ui:tool.eraser` | Eraser | `cmd:tool.select { tool: eraser }` | `E` | `document_open` | `ui:predicate.tool_active` | Erases pixels of the active layer. |
| `ui:tool.spray` | Spray | `cmd:tool.select { tool: spray }` | `Shift+B` | `document_open` | `ui:predicate.tool_active` | Sprays pixels within the brush radius. |
| `ui:tool.line` | Line | `cmd:tool.select { tool: line }` | `L` | `document_open` | `ui:predicate.tool_active` | Draws a straight line between press and release. |
| `ui:tool.curve` | Curve | `cmd:tool.select { tool: curve }` | `Shift+L` | `document_open` | `ui:predicate.tool_active` | Draws a curve through its control points. |
| `ui:tool.rectangle` | Rectangle | `cmd:tool.select { tool: rectangle }` | `U` | `document_open` | `ui:predicate.tool_active` | Draws a rectangle outline; a second press of `U` selects Filled Rectangle. |
| `ui:tool.filled_rectangle` | Filled rectangle | `cmd:tool.select { tool: filled_rectangle }` | `U` (second press) | `document_open` | `ui:predicate.tool_active` | Draws a filled rectangle. Its key is the second state of `U`. |
| `ui:tool.ellipse` | Ellipse | `cmd:tool.select { tool: ellipse }` | `Shift+U` | `document_open` | `ui:predicate.tool_active` | Draws an ellipse outline; a second press of `Shift+U` selects Filled Ellipse. |
| `ui:tool.filled_ellipse` | Filled ellipse | `cmd:tool.select { tool: filled_ellipse }` | `Shift+U` (second press) | `document_open` | `ui:predicate.tool_active` | Draws a filled ellipse. Its key is the second state of `Shift+U`. |
| `ui:tool.contour` | Contour | `cmd:tool.select { tool: contour }` | `D` | `document_open` | `ui:predicate.tool_active` | Draws a freehand contour. |
| `ui:tool.polygon` | Polygon | `cmd:tool.select { tool: polygon }` | `Shift+D` | `document_open` | `ui:predicate.tool_active` | Draws a polygon by clicks. |
| `ui:tool.paint_bucket` | Paint bucket | `cmd:tool.select { tool: paint_bucket }` | `G` | `document_open` | `ui:predicate.tool_active` | Fills a contiguous region of the active layer. |
| `ui:tool.gradient` | Gradient | `cmd:tool.select { tool: gradient }` | `Shift+G` | `document_open` | `ui:predicate.tool_active` | Fills a region with a colour gradient. |
| `ui:tool.blur` | Blur | `cmd:tool.select { tool: blur }` | `R` | `document_open` | `ui:predicate.tool_active` | Blurs the pixels under the stroke. |
| `ui:tool.jumble` | Jumble | `cmd:tool.select { tool: jumble }` | `R` (second press) | `document_open` | `ui:predicate.tool_active` | Displaces pixels randomly within the brush. |
| `ui:tool.eyedropper` | Eyedropper | `cmd:tool.select { tool: eyedropper }` | `I` | `document_open` | `ui:predicate.tool_active` | Picks a colour from the canvas (`Alt` while held). |
| `ui:tool.hand` | Hand | `cmd:tool.select { tool: hand }` | `H` | `document_open` | `ui:predicate.tool_active` | Pans the view (`Space` while held). |
| `ui:tool.zoom` | Zoom | `cmd:tool.select { tool: zoom }` | `Z` | `document_open` | `ui:predicate.tool_active` | Zooms the view by clicks. |
| `ui:tool.move` | Move | `cmd:tool.select { tool: move }` | `V` | `document_open` | `ui:predicate.tool_active` | Moves the active layer's content (`Ctrl` while held). |
| `ui:tool.rectangular_marquee` | Rectangular marquee | `cmd:tool.select { tool: rectangular_marquee }` | `M` | `document_open` | `ui:predicate.tool_active` | Selects a rectangle of pixels. |
| `ui:tool.lasso` | Lasso | `cmd:tool.select { tool: lasso }` | `Q` | `document_open` | `ui:predicate.tool_active` | Selects a freehand region of pixels. |
| `ui:tool.magic_wand` | Magic wand | `cmd:tool.select { tool: magic_wand }` | `W` | `document_open` | `ui:predicate.tool_active` | Selects a region of similar colour. |
| `ui:tool.elliptical_marquee` | Elliptical marquee | `cmd:tool.select { tool: elliptical_marquee }` | `Shift+M` | `document_open` | `ui:predicate.tool_active` | Selects an ellipse of pixels inscribed in the dragged rectangle (ADR-1181). |
| `ui:tool.polygonal_lasso` | Polygonal lasso | `cmd:tool.select { tool: polygonal_lasso }` | `Shift+Q` | `document_open` | `ui:predicate.tool_active` | Selects the region inside the clicked vertices (ADR-1181). |
| `ui:tool.text` | Text | `cmd:tool.select { tool: text }` | `T` | `document_open` | `ui:predicate.tool_active` | Types text on the canvas and writes it into the active cel (ASE tools/text-tool.md). |
| `ui:tool.brush` | Brush | `cmd:tool.select { tool: brush }` | — | `document_open` | `ui:predicate.tool_active` | Paints with the active custom brush of the library (ADR-1552; `editor/pixel-editor/tools/pencil-eraser-spray.md` section 4A). |
| `ui:tool.select_by_color` | Select by colour | `cmd:tool.select { tool: select_by_color }` | — | `document_open` | `ui:predicate.tool_active` | Selects every pixel of the colour under the pointer, wherever it is (the wand with contiguity off, ADR-1552). |

The 27 rows above and the two earlier rows are the `ToolId` variants of `editor/pixel-editor/tools/stroke-model.md` section 2, one each,
in serial form (`snake_case`). `ui:tool.<name>` names the variant. The active tool is `ToolState.active` (`editor/pixel-editor/colour.md`
section 3); `ui:predicate.tool_active` reads it. Keys are the defaults of `editor/pixel-editor/tools/navigation-picking.md` section 6, and
`—` means that part of that table assigns none.

The Tools menu's `tool` submenu is generated (menus-predicates.md §6): one row per tool of `qry:tool.list`, id `ui:menu.tools.tool.<name>`,
action `cmd:tool.select { tool: <name> }`, checked by `tool_active`.

Note: the chords `X` and `D` are Eidovra defaults (ADR-0497 §5.3). Tool chords such as `B` for Pencil are owned by ASE (ADR-0497 §5.1
and ADR-0455) and are shown on the tool rows of the generated submenu, not repeated here.

**The items of the menu as definitions (WG-6729).** `menu.tools.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.tools.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.tools
def menu.tools.item :: app_state -> int -> ui.menu_item.
menu.tools.item(State, I) :=
    ( I == 0 -> Sub(Name("tool"), view.label("Tool"), [ Entry(At(Name("pencil"), NoKey(), Auto(), 14001), view.label("Pencil"), "B", menu.pred.document_open(State), menu.tool_checked(State, 0), help.tip(14001), help.text(14001))
                         , Entry(At(Name("eraser"), NoKey(), Auto(), 14002), view.label("Eraser"), "E", menu.pred.document_open(State), menu.tool_checked(State, 1), help.tip(14002), help.text(14002))
                         , Entry(At(Name("spray"), NoKey(), Auto(), 14003), view.label("Spray"), "Shift+B", menu.pred.document_open(State), menu.tool_checked(State, 2), help.tip(14003), help.text(14003))
                         , Entry(At(Name("line"), NoKey(), Auto(), 14004), view.label("Line"), "L", menu.pred.document_open(State), menu.tool_checked(State, 3), help.tip(14004), help.text(14004))
                         , Entry(At(Name("curve"), NoKey(), Auto(), 14005), view.label("Curve"), "Shift+L", menu.pred.document_open(State), menu.tool_checked(State, 4), help.tip(14005), help.text(14005))
                         , Entry(At(Name("rectangle"), NoKey(), Auto(), 14006), view.label("Rectangle"), "U", menu.pred.document_open(State), menu.tool_checked(State, 5), help.tip(14006), help.text(14006))
                         , Entry(At(Name("filled-rectangle"), NoKey(), Auto(), 14007), view.label("Filled rectangle"), "U", menu.pred.document_open(State), menu.tool_checked(State, 6), help.tip(14007), help.text(14007))
                         , Entry(At(Name("ellipse"), NoKey(), Auto(), 14008), view.label("Ellipse"), "Shift+U", menu.pred.document_open(State), menu.tool_checked(State, 7), help.tip(14008), help.text(14008))
                         , Entry(At(Name("filled-ellipse"), NoKey(), Auto(), 14009), view.label("Filled ellipse"), "Shift+U", menu.pred.document_open(State), menu.tool_checked(State, 8), help.tip(14009), help.text(14009))
                         , Entry(At(Name("contour"), NoKey(), Auto(), 14010), view.label("Contour"), "D", menu.pred.document_open(State), menu.tool_checked(State, 9), help.tip(14010), help.text(14010))
                         , Entry(At(Name("polygon"), NoKey(), Auto(), 14011), view.label("Polygon"), "Shift+D", menu.pred.document_open(State), menu.tool_checked(State, 10), help.tip(14011), help.text(14011))
                         , Entry(At(Name("paint-bucket"), NoKey(), Auto(), 14012), view.label("Paint bucket"), "G", menu.pred.document_open(State), menu.tool_checked(State, 11), help.tip(14012), help.text(14012))
                         , Entry(At(Name("gradient"), NoKey(), Auto(), 14013), view.label("Gradient"), "Shift+G", menu.pred.document_open(State), menu.tool_checked(State, 12), help.tip(14013), help.text(14013))
                         , Entry(At(Name("blur"), NoKey(), Auto(), 14014), view.label("Blur"), "R", menu.pred.document_open(State), menu.tool_checked(State, 13), help.tip(14014), help.text(14014))
                         , Entry(At(Name("jumble"), NoKey(), Auto(), 14015), view.label("Jumble"), "R", menu.pred.document_open(State), menu.tool_checked(State, 14), help.tip(14015), help.text(14015))
                         , Entry(At(Name("eyedropper"), NoKey(), Auto(), 14016), view.label("Eyedropper"), "I", menu.pred.document_open(State), menu.tool_checked(State, 15), help.tip(14016), help.text(14016))
                         , Entry(At(Name("hand"), NoKey(), Auto(), 14017), view.label("Hand"), "H", menu.pred.document_open(State), menu.tool_checked(State, 16), help.tip(14017), help.text(14017))
                         , Entry(At(Name("zoom"), NoKey(), Auto(), 14018), view.label("Zoom"), "Z", menu.pred.document_open(State), menu.tool_checked(State, 17), help.tip(14018), help.text(14018))
                         , Entry(At(Name("move"), NoKey(), Auto(), 14019), view.label("Move"), "V", menu.pred.document_open(State), menu.tool_checked(State, 18), help.tip(14019), help.text(14019))
                         , Entry(At(Name("rectangular-marquee"), NoKey(), Auto(), 14020), view.label("Rectangular marquee"), "M", menu.pred.document_open(State), menu.tool_checked(State, 19), help.tip(14020), help.text(14020))
                         , Entry(At(Name("lasso"), NoKey(), Auto(), 14021), view.label("Lasso"), "Q", menu.pred.document_open(State), menu.tool_checked(State, 20), help.tip(14021), help.text(14021))
                         , Entry(At(Name("magic-wand"), NoKey(), Auto(), 14022), view.label("Magic wand"), "W", menu.pred.document_open(State), menu.tool_checked(State, 21), help.tip(14022), help.text(14022))
                         , Entry(At(Name("slice"), NoKey(), Auto(), 14023), view.label("Slice"), "Shift+C", menu.pred.document_open(State), menu.tool_checked(State, 22), help.tip(14023), help.text(14023))
                         , Entry(At(Name("draw-tiles"), NoKey(), Auto(), 14024), view.label("Draw tiles"), "", menu.pred.document_open(State), menu.tool_checked(State, 23), help.tip(14024), help.text(14024))
                         , Entry(At(Name("elliptical-marquee"), NoKey(), Auto(), 14025), view.label("Elliptical marquee"), "Shift+M", menu.pred.document_open(State), menu.tool_checked(State, 24), help.tip(14025), help.text(14025))
                         , Entry(At(Name("polygonal-lasso"), NoKey(), Auto(), 14026), view.label("Polygonal lasso"), "Shift+Q", menu.pred.document_open(State), menu.tool_checked(State, 25), help.tip(14026), help.text(14026))
                         , Entry(At(Name("text"), NoKey(), Auto(), 14027), view.label("Text"), "T", menu.pred.document_open(State), menu.tool_checked(State, 26), help.tip(14027), help.text(14027))
                         , Entry(At(Name("brush"), NoKey(), Auto(), 14028), view.label("Brush"), "", menu.pred.document_open(State), menu.tool_checked(State, 27), help.tip(14028), help.text(14028))
                         , Entry(At(Name("select-by-colour"), NoKey(), Auto(), 14029), view.label("Select by colour"), "", menu.pred.document_open(State), menu.tool_checked(State, 28), help.tip(14029), help.text(14029)) ], "", "")
    ; I == 1 -> Separator()
    ; I == 2 -> Entry(At(Name("tool-settings"), NoKey(), Auto(), 14030), view.label("Tool options…"), "", true, false, help.tip(14030), help.text(14030))
    ; I == 3 -> Separator()
    ; I == 4 -> Entry(At(Name("brushes"), NoKey(), Auto(), 14031), view.label("Brushes"), "", true, false, help.tip(14031), help.text(14031))
    ; I == 5 -> Entry(At(Name("new-brush"), NoKey(), Auto(), 14032), view.label("New custom brush…"), "Mod+B", menu.pred.mask_active(State), false, help.tip(14032), help.text(14032))
    ; I == 6 -> Entry(At(Name("delete-brush"), NoKey(), Auto(), 14033), view.label("Delete brush"), "", true, false, help.tip(14033), help.text(14033))
    ; I == 7 -> Separator()
    ; I == 8 -> Entry(At(Name("swap-colors"), NoKey(), Auto(), 14034), view.label("Swap foreground and background"), "X", true, false, help.tip(14034), help.text(14034))
    ; I == 9 -> Entry(At(Name("reset-colors"), NoKey(), Auto(), 14035), view.label("Reset colors"), "D", true, false, help.tip(14035), help.text(14035))
    ; I == 10 -> Entry(At(Name("palette-add"), NoKey(), Auto(), 14036), view.label("Add palette entry…"), "", menu.pred.document_open(State), false, help.tip(14036), help.text(14036))
    ; I == 11 -> Entry(At(Name("palette-sort"), NoKey(), Auto(), 14037), view.label("Sort palette"), "", menu.pred.document_open(State), false, help.tip(14037), help.text(14037))
    ; I == 12 -> Entry(At(Name("palette-library"), NoKey(), Auto(), 14038), view.label("New palette library…"), "", menu.pred.project_open(State), false, help.tip(14038), help.text(14038))
    ; I == 13 -> Separator()
    ; I == 14 -> Entry(At(Name("new-material"), NoKey(), Auto(), 14039), view.label("New material…"), "", menu.pred.project_open(State), false, help.tip(14039), help.text(14039))
    ; I == 15 -> Entry(At(Name("apply-preset"), NoKey(), Auto(), 14040), view.label("Apply art direction preset…"), "", menu.pred.project_open(State), false, help.tip(14040), help.text(14040))
    ; I == 16 -> Entry(At(Name("set-projection"), NoKey(), Auto(), 14041), view.label("Projection…"), "", menu.pred.project_open(State), false, help.tip(14041), help.text(14041))
    ; I == 17 -> Separator()
    ; I == 18 -> Entry(At(Name("agent-revoke-all"), NoKey(), Auto(), 14042), view.label("Revoke all agent grants…"), "", menu.pred.mcp_connected(State), false, help.tip(14042), help.text(14042))
    ; I == 19 -> Entry(At(Name("agent-revoke"), NoKey(), Auto(), 14043), view.label("Revoke an agent grant…"), "", menu.pred.mcp_connected(State), false, help.tip(14043), help.text(14043))
    ; I == 20 -> Entry(At(Name("agent-access"), NoKey(), Auto(), 14044), view.label("Agent access…"), "", true, false, help.tip(14044), help.text(14044))  ; Separator() ).

def menu.tools.items :: app_state -> array(ui.menu_item).
menu.tools.items(State) := array.tabulate(21, I, menu.tools.item(State, I)).
```

## 2. Window

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.window.panels` | Panels | submenu | — | `always` | — | Opens or closes each panel; rows are generated from the panel registry. |
| `ui:menu.window.workspaces` | Workspaces | submenu | — | `always` | — | Switches the active workspace with `cmd:workspace.activate`; rows are generated from the workspace list. |
| `ui:menu.window.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.window.save_workspace` | Save workspace as… | `cmd:workspace.save_preset` (form) | — | `always` | — | Saves the current layout as a user workspace. |
| `ui:menu.window.reset_workspace` | Reset workspace | `cmd:workspace.reset_layout { workspace: active }` | — | `always` | — | Restores the built-in layout of the active workspace. |
| `ui:menu.window.manage_workspaces` | Manage workspaces… | `cmd:ui.modal_open { kind: WorkspaceManager }` | — | `always` | — | Renames, deletes, imports and exports workspaces. |
| `ui:menu.window.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.window.palette` | Command palette… | `cmd:ui.palette_open { seed_query: "" }` | `Mod+Shift+A` (browser `Mod+Alt+Shift+A`) | `always` | — | Opens the command palette. |
| `ui:menu.window.focus_menu` | Focus menu bar | `cmd:ui.focus_set { region: MenuBar }` | `F10` | `always` | — | Moves keyboard focus to the menu bar. |
| `ui:menu.window.next_region` | Next region | `cmd:ui.focus_set { region: next }` | `F6` | `always` | — | Moves focus to the next region. |
| `ui:menu.window.previous_region` | Previous region | `cmd:ui.focus_set { region: previous }` | `Shift+F6` | `always` | — | Moves focus to the previous region. |
| `ui:menu.window.jobs` | Jobs | `cmd:panel.open { panel: jobs, placement: Restore }` | — | `always` | — | Opens the jobs panel. |
| `ui:menu.window.reference_board` | Reference board | `cmd:panel.open { panel: reference_board, placement: Restore }` | — | `always` | — | Opens a reference board panel (several instances are allowed). |
| `ui:menu.window.timelapse_start` | Timelapse: start recording | `cmd:anim.timelapse_start` (form) | — | `sprite_active` | — | Starts recording the active sprite's revisions as a timelapse. |
| `ui:menu.window.timelapse_stop` | Timelapse: stop recording | `cmd:anim.timelapse_stop` | — | `sprite_active` | — | Stops the recording timelapse. |
| `ui:menu.window.timelapse_export` | Timelapse: export… | `cmd:anim.timelapse_export` (form) | — | `sprite_active` | — | Exports a timelapse as a GIF or a PNG sequence. |

Notes: `cmd:ui.focus_set { region: next }` and `previous` are the two relative targets of `cmd:ui.focus_set`; the boundary resolves them to
a concrete region with focus-and-keyboard.md §2 before submitting the command, so the command always carries a concrete `FocusRegion`.

**The items of the menu as definitions (WG-6729).** `menu.window.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.window.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.window
def menu.window.item :: app_state -> int -> ui.menu_item.
menu.window.item(State, I) :=
    ( I == 0 -> Sub(Name("panels"), view.label("Panels"), [ Entry(At(Name("viewport"), NoKey(), Auto(), 15001), view.label("Viewport"), "", true, false, help.tip(15001), help.text(15001))
                         , Entry(At(Name("timeline"), NoKey(), Auto(), 15002), view.label("Timeline"), "", true, false, help.tip(15002), help.text(15002))
                         , Entry(At(Name("properties"), NoKey(), Auto(), 15003), view.label("Properties"), "", true, false, help.tip(15003), help.text(15003))
                         , Entry(At(Name("jobs"), NoKey(), Auto(), 15004), view.label("Jobs"), "", true, false, help.tip(15004), help.text(15004))
                         , Entry(At(Name("log"), NoKey(), Auto(), 15005), view.label("Log"), "", true, false, help.tip(15005), help.text(15005))
                         , Entry(At(Name("diagnostics"), NoKey(), Auto(), 15006), view.label("Diagnostics"), "", true, false, help.tip(15006), help.text(15006))
                         , Entry(At(Name("asset-browser"), NoKey(), Auto(), 15007), view.label("Asset browser"), "", true, false, help.tip(15007), help.text(15007))
                         , Entry(At(Name("project-explorer"), NoKey(), Auto(), 15008), view.label("Project explorer"), "", true, false, help.tip(15008), help.text(15008))
                         , Entry(At(Name("document-hierarchy"), NoKey(), Auto(), 15009), view.label("Document hierarchy"), "", true, false, help.tip(15009), help.text(15009))
                         , Entry(At(Name("layer-hierarchy"), NoKey(), Auto(), 15010), view.label("Layer hierarchy"), "", true, false, help.tip(15010), help.text(15010))
                         , Entry(At(Name("scene-hierarchy"), NoKey(), Auto(), 15011), view.label("Scene hierarchy"), "", true, false, help.tip(15011), help.text(15011))
                         , Entry(At(Name("generator-graph"), NoKey(), Auto(), 15012), view.label("Generator graph"), "", true, false, help.tip(15012), help.text(15012))
                         , Entry(At(Name("generation-parameters"), NoKey(), Auto(), 15013), view.label("Generation parameters"), "", true, false, help.tip(15013), help.text(15013))
                         , Entry(At(Name("transform"), NoKey(), Auto(), 15014), view.label("Transform"), "", true, false, help.tip(15014), help.text(15014))
                         , Entry(At(Name("geometry"), NoKey(), Auto(), 15015), view.label("Geometry"), "", true, false, help.tip(15015), help.text(15015))
                         , Entry(At(Name("skeleton"), NoKey(), Auto(), 15016), view.label("Skeleton"), "", true, false, help.tip(15016), help.text(15016))
                         , Entry(At(Name("joint-constraints"), NoKey(), Auto(), 15017), view.label("Joint constraints"), "", true, false, help.tip(15017), help.text(15017))
                         , Entry(At(Name("preview"), NoKey(), Auto(), 15018), view.label("Preview"), "", true, false, help.tip(15018), help.text(15018))
                         , Entry(At(Name("ik-targets"), NoKey(), Auto(), 15019), view.label("IK targets"), "", true, false, help.tip(15019), help.text(15019))
                         , Entry(At(Name("physics-parameters"), NoKey(), Auto(), 15020), view.label("Physics parameters"), "", true, false, help.tip(15020), help.text(15020))
                         , Entry(At(Name("selection-properties"), NoKey(), Auto(), 15021), view.label("Selection properties"), "", true, false, help.tip(15021), help.text(15021))
                         , Entry(At(Name("materials"), NoKey(), Auto(), 15022), view.label("Materials"), "", true, false, help.tip(15022), help.text(15022))
                         , Entry(At(Name("palettes"), NoKey(), Auto(), 15023), view.label("Palettes"), "", true, false, help.tip(15023), help.text(15023))
                         , Entry(At(Name("brushes"), NoKey(), Auto(), 15024), view.label("Brushes"), "", true, false, help.tip(15024), help.text(15024))
                         , Entry(At(Name("colour"), NoKey(), Auto(), 15025), view.label("Colour"), "", true, false, help.tip(15025), help.text(15025))
                         , Entry(At(Name("animation-curves"), NoKey(), Auto(), 15026), view.label("Animation curves"), "", true, false, help.tip(15026), help.text(15026))
                         , Entry(At(Name("frames-and-cels"), NoKey(), Auto(), 15027), view.label("Frames and cels"), "", true, false, help.tip(15027), help.text(15027))
                         , Entry(At(Name("tilesets"), NoKey(), Auto(), 15028), view.label("Tilesets"), "", true, false, help.tip(15028), help.text(15028))
                         , Entry(At(Name("art-direction"), NoKey(), Auto(), 15029), view.label("Art direction"), "", true, false, help.tip(15029), help.text(15029))
                         , Entry(At(Name("export-settings"), NoKey(), Auto(), 15030), view.label("Export settings"), "", true, false, help.tip(15030), help.text(15030))
                         , Entry(At(Name("revision-history"), NoKey(), Auto(), 15031), view.label("Revision history"), "", true, false, help.tip(15031), help.text(15031))
                         , Entry(At(Name("performance-profiling"), NoKey(), Auto(), 15032), view.label("Performance profiling"), "", true, false, help.tip(15032), help.text(15032))
                         , Entry(At(Name("mcp-operations"), NoKey(), Auto(), 15033), view.label("MCP operations"), "", true, false, help.tip(15033), help.text(15033))
                         , Entry(At(Name("agent-generated-changes"), NoKey(), Auto(), 15034), view.label("Agent-generated changes"), "", true, false, help.tip(15034), help.text(15034))
                         , Entry(At(Name("tool-options"), NoKey(), Auto(), 15035), view.label("Tool options"), "", true, false, help.tip(15035), help.text(15035))
                         , Entry(At(Name("animation-layers"), NoKey(), Auto(), 15036), view.label("Animation layers"), "", true, false, help.tip(15036), help.text(15036))
                         , Entry(At(Name("animation-states"), NoKey(), Auto(), 15037), view.label("Animation states"), "", true, false, help.tip(15037), help.text(15037))
                         , Entry(At(Name("art-metrics"), NoKey(), Auto(), 15038), view.label("Art metrics"), "", true, false, help.tip(15038), help.text(15038))
                         , Entry(At(Name("document-overrides"), NoKey(), Auto(), 15039), view.label("Document overrides"), "", true, false, help.tip(15039), help.text(15039))
                         , Entry(At(Name("reference-scenes"), NoKey(), Auto(), 15040), view.label("Reference scenes"), "", true, false, help.tip(15040), help.text(15040))
                         , Entry(At(Name("projection"), NoKey(), Auto(), 15041), view.label("Projection"), "", true, false, help.tip(15041), help.text(15041))
                         , Entry(At(Name("colour-ramps"), NoKey(), Auto(), 15042), view.label("Colour ramps"), "", true, false, help.tip(15042), help.text(15042))
                         , Entry(At(Name("biomes"), NoKey(), Auto(), 15043), view.label("Biomes"), "", true, false, help.tip(15043), help.text(15043))
                         , Entry(At(Name("scene-settings"), NoKey(), Auto(), 15044), view.label("Scene settings"), "", true, false, help.tip(15044), help.text(15044))
                         , Entry(At(Name("depth-layers"), NoKey(), Auto(), 15045), view.label("Depth layers"), "", true, false, help.tip(15045), help.text(15045))
                         , Entry(At(Name("scatter-rules"), NoKey(), Auto(), 15046), view.label("Scatter rules"), "", true, false, help.tip(15046), help.text(15046))
                         , Entry(At(Name("lights"), NoKey(), Auto(), 15047), view.label("Lights"), "", true, false, help.tip(15047), help.text(15047))
                         , Entry(At(Name("physics-bodies"), NoKey(), Auto(), 15048), view.label("Physics bodies"), "", true, false, help.tip(15048), help.text(15048))
                         , Entry(At(Name("force-fields"), NoKey(), Auto(), 15049), view.label("Force fields"), "", true, false, help.tip(15049), help.text(15049))
                         , Entry(At(Name("simulation-timeline"), NoKey(), Auto(), 15050), view.label("Simulation timeline"), "", true, false, help.tip(15050), help.text(15050))
                         , Entry(At(Name("simulation-controls"), NoKey(), Auto(), 15051), view.label("Simulation controls"), "", true, false, help.tip(15051), help.text(15051))
                         , Entry(At(Name("skin-weights"), NoKey(), Auto(), 15052), view.label("Skin weights"), "", true, false, help.tip(15052), help.text(15052))
                         , Entry(At(Name("surface-inspector"), NoKey(), Auto(), 15053), view.label("Surface inspector"), "", true, false, help.tip(15053), help.text(15053))
                         , Entry(At(Name("variations"), NoKey(), Auto(), 15054), view.label("Variations"), "", true, false, help.tip(15054), help.text(15054))
                         , Entry(At(Name("variation-set"), NoKey(), Auto(), 15055), view.label("Variation set"), "", true, false, help.tip(15055), help.text(15055))
                         , Entry(At(Name("generator-source"), NoKey(), Auto(), 15056), view.label("Generator source"), "", true, false, help.tip(15056), help.text(15056))
                         , Entry(At(Name("palette-usage"), NoKey(), Auto(), 15057), view.label("Palette usage"), "", true, false, help.tip(15057), help.text(15057))
                         , Entry(At(Name("palette-remap"), NoKey(), Auto(), 15058), view.label("Palette remap"), "", true, false, help.tip(15058), help.text(15058))
                         , Entry(At(Name("patterns"), NoKey(), Auto(), 15059), view.label("Patterns"), "", true, false, help.tip(15059), help.text(15059))
                         , Entry(At(Name("pattern-editor"), NoKey(), Auto(), 15060), view.label("Pattern editor"), "", true, false, help.tip(15060), help.text(15060))
                         , Entry(At(Name("agent-sessions"), NoKey(), Auto(), 15061), view.label("Agent sessions"), "", true, false, help.tip(15061), help.text(15061))
                         , Entry(At(Name("agent-permissions"), NoKey(), Auto(), 15062), view.label("Agent permissions"), "", true, false, help.tip(15062), help.text(15062))
                         , Entry(At(Name("render-bindings"), NoKey(), Auto(), 15063), view.label("Render bindings"), "", true, false, help.tip(15063), help.text(15063))
                         , Entry(At(Name("terrain"), NoKey(), Auto(), 15064), view.label("Terrain"), "", true, false, help.tip(15064), help.text(15064))
                         , Entry(At(Name("recover-files"), NoKey(), Auto(), 15065), view.label("Recover files"), "", true, false, help.tip(15065), help.text(15065)) ], "", "")
    ; I == 1 -> Sub(Name("workspaces"), view.label("Workspaces"), [ Entry(At(Name("pixel-editing"), NoKey(), Auto(), 15066), view.label("Pixel editing"), "", true, menu.workspace_checked(State, 0), help.tip(15066), help.text(15066))
                         , Entry(At(Name("procedural-synthesis"), NoKey(), Auto(), 15067), view.label("Procedural synthesis"), "", true, menu.workspace_checked(State, 1), help.tip(15067), help.text(15067))
                         , Entry(At(Name("asset-variations"), NoKey(), Auto(), 15068), view.label("Asset variations"), "", true, menu.workspace_checked(State, 2), help.tip(15068), help.text(15068))
                         , Entry(At(Name("geometry-editing"), NoKey(), Auto(), 15069), view.label("Geometry editing"), "", true, menu.workspace_checked(State, 3), help.tip(15069), help.text(15069))
                         , Entry(At(Name("skeletal-rigging"), NoKey(), Auto(), 15070), view.label("Skeletal rigging"), "", true, menu.workspace_checked(State, 4), help.tip(15070), help.text(15070))
                         , Entry(At(Name("animation"), NoKey(), Auto(), 15071), view.label("Animation"), "", true, menu.workspace_checked(State, 5), help.tip(15071), help.text(15071))
                         , Entry(At(Name("physics-experimentation"), NoKey(), Auto(), 15072), view.label("Physics experimentation"), "", true, menu.workspace_checked(State, 6), help.tip(15072), help.text(15072))
                         , Entry(At(Name("material-and-palette-editing"), NoKey(), Auto(), 15073), view.label("Material and palette editing"), "", true, menu.workspace_checked(State, 7), help.tip(15073), help.text(15073))
                         , Entry(At(Name("scene-composition"), NoKey(), Auto(), 15074), view.label("Scene composition"), "", true, menu.workspace_checked(State, 8), help.tip(15074), help.text(15074))
                         , Entry(At(Name("art-direction"), NoKey(), Auto(), 15075), view.label("Art direction"), "", true, menu.workspace_checked(State, 9), help.tip(15075), help.text(15075))
                         , Entry(At(Name("export-and-compilation"), NoKey(), Auto(), 15076), view.label("Export and compilation"), "", true, menu.workspace_checked(State, 10), help.tip(15076), help.text(15076))
                         , Entry(At(Name("mcp-activity-and-inspection"), NoKey(), Auto(), 15077), view.label("MCP activity and inspection"), "", true, menu.workspace_checked(State, 11), help.tip(15077), help.text(15077)) ], "", "")
    ; I == 2 -> Separator()
    ; I == 3 -> Entry(At(Name("save-workspace"), NoKey(), Auto(), 15078), view.label("Save workspace as…"), "", true, false, help.tip(15078), help.text(15078))
    ; I == 4 -> Entry(At(Name("reset-workspace"), NoKey(), Auto(), 15079), view.label("Reset workspace"), "", true, false, help.tip(15079), help.text(15079))
    ; I == 5 -> Entry(At(Name("manage-workspaces"), NoKey(), Auto(), 15080), view.label("Manage workspaces…"), "", true, false, help.tip(15080), help.text(15080))
    ; I == 6 -> Separator()
    ; I == 7 -> Entry(At(Name("palette"), NoKey(), Auto(), 15081), view.label("Command palette…"), "Mod+Shift+A", true, false, help.tip(15081), help.text(15081))
    ; I == 8 -> Entry(At(Name("focus-menu"), NoKey(), Auto(), 15082), view.label("Focus menu bar"), "F10", true, false, help.tip(15082), help.text(15082))
    ; I == 9 -> Entry(At(Name("next-region"), NoKey(), Auto(), 15083), view.label("Next region"), "F6", true, false, help.tip(15083), help.text(15083))
    ; I == 10 -> Entry(At(Name("previous-region"), NoKey(), Auto(), 15084), view.label("Previous region"), "Shift+F6", true, false, help.tip(15084), help.text(15084))
    ; I == 11 -> Entry(At(Name("jobs"), NoKey(), Auto(), 15085), view.label("Jobs"), "", true, false, help.tip(15085), help.text(15085))
    ; I == 12 -> Entry(At(Name("reference-board"), NoKey(), Auto(), 15086), view.label("Reference board"), "", true, false, help.tip(15086), help.text(15086))
    ; I == 13 -> Entry(At(Name("timelapse-start"), NoKey(), Auto(), 15087), view.label("Timelapse: start recording"), "", menu.pred.sprite_active(State), false, help.tip(15087), help.text(15087))
    ; I == 14 -> Entry(At(Name("timelapse-stop"), NoKey(), Auto(), 15088), view.label("Timelapse: stop recording"), "", menu.pred.sprite_active(State), false, help.tip(15088), help.text(15088))
    ; I == 15 -> Entry(At(Name("timelapse-export"), NoKey(), Auto(), 15089), view.label("Timelapse: export…"), "", menu.pred.sprite_active(State), false, help.tip(15089), help.text(15089))  ; Separator() ).

def menu.window.items :: app_state -> array(ui.menu_item).
menu.window.items(State) := array.tabulate(16, I, menu.window.item(State, I)).
```

## 3. Settings

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.settings.preferences` | Preferences… | `cmd:ui.modal_open { kind: Preferences }` | `Mod+,` | `always` | — | Opens the preferences dialog. |
| `ui:menu.settings.keymap` | Keyboard shortcuts… | `cmd:ui.modal_open { kind: KeymapEditor }` | — | `always` | — | Edits the keymap profile. |
| `ui:menu.settings.theme` | Theme | submenu | — | `always` | — | Chooses the theme. |
| `ui:menu.settings.theme_system` | Match system | `cmd:prefs.set { change: Theme(System) }` | — | `always` | `ui:predicate.theme_system` | Follows the operating-system theme. |
| `ui:menu.settings.theme_light` | Light | `cmd:prefs.set { change: Theme(Light) }` | — | `always` | `ui:predicate.theme_light` | Uses the light theme. |
| `ui:menu.settings.theme_dark` | Dark | `cmd:prefs.set { change: Theme(Dark) }` | — | `always` | `ui:predicate.theme_dark` | Uses the dark theme. |
| `ui:menu.settings.ui_scale` | Interface scale… | `cmd:prefs.set { change: UiScale(v) }` (form) | — | `always` | — | Sets the interface scale from 75 % to 200 % in steps of 5. |
| `ui:menu.settings.gpu_backend` | Graphics backend… | `cmd:prefs.set { change: GpuBackend(v) }` (form) | — | `always` | — | Chooses the GPU backend; takes effect at the next start. |
| `ui:menu.settings.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.settings.reset_layouts` | Reset all workspace layouts | `cmd:prefs.reset { scope: Group(Layout) }` | — | `always` | — | Restores every built-in workspace and removes the user workspaces after confirmation. |
| `ui:menu.settings.reset_preferences` | Reset preferences | `cmd:prefs.reset { scope: All }` | — | `always` | — | Restores every preference after confirmation. |

Note: `Mod+,` is an Eidovra default (ADR-0497 §5.3), recorded for later verification. The browser profile binds the same chord.

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.settings.pen_and_touch` is defined in `panels/edit-input-settings.md`.

**The items of the menu as definitions (WG-6729).** `menu.settings.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.settings.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.settings
def menu.settings.item :: app_state -> int -> ui.menu_item.
menu.settings.item(State, I) :=
    ( I == 0 -> Entry(At(Name("preferences"), NoKey(), Auto(), 16001), view.label("Preferences…"), "Mod+,", true, false, help.tip(16001), help.text(16001))
    ; I == 1 -> Entry(At(Name("keymap"), NoKey(), Auto(), 16002), view.label("Keyboard shortcuts…"), "", true, false, help.tip(16002), help.text(16002))
    ; I == 2 -> Sub(Name("theme"), view.label("Theme"), [ Entry(At(Name("theme-system"), NoKey(), Auto(), 16003), view.label("Match system"), "", true, menu.pred.theme_system(State), help.tip(16003), help.text(16003))
                         , Entry(At(Name("theme-light"), NoKey(), Auto(), 16004), view.label("Light"), "", true, menu.pred.theme_light(State), help.tip(16004), help.text(16004))
                         , Entry(At(Name("theme-dark"), NoKey(), Auto(), 16005), view.label("Dark"), "", true, menu.pred.theme_dark(State), help.tip(16005), help.text(16005)) ], "", "")
    ; I == 3 -> Entry(At(Name("ui-scale"), NoKey(), Auto(), 16006), view.label("Interface scale…"), "", true, false, help.tip(16006), help.text(16006))
    ; I == 4 -> Entry(At(Name("gpu-backend"), NoKey(), Auto(), 16007), view.label("Graphics backend…"), "", true, false, help.tip(16007), help.text(16007))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("reset-layouts"), NoKey(), Auto(), 16008), view.label("Reset all workspace layouts"), "", true, false, help.tip(16008), help.text(16008))
    ; I == 7 -> Entry(At(Name("reset-preferences"), NoKey(), Auto(), 16009), view.label("Reset preferences"), "", true, false, help.tip(16009), help.text(16009))
    ; I == 8 -> Entry(At(Name("pen-and-touch"), NoKey(), Auto(), 16010), view.label("Pen and touch…"), "", true, false, help.tip(16010), help.text(16010))  ; Separator() ).

def menu.settings.items :: app_state -> array(ui.menu_item).
menu.settings.items(State) := array.tabulate(9, I, menu.settings.item(State, I)).
```

## 4. Help

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.help.documentation` | Documentation | `cmd:ui.open_external { target: Documentation }` | — | `always` | — | Opens the documentation in the default browser. |
| `ui:menu.help.keyboard` | Keyboard shortcuts | `cmd:ui.modal_open { kind: KeyboardShortcuts }` | — | `always` | — | Lists every shortcut of the active profile. |
| `ui:menu.help.show_log` | Show log | `cmd:panel.open { panel: log, placement: Restore }` | — | `always` | — | Opens the diagnostics log panel. |
| `ui:menu.help.log_level` | Log level | submenu | — | `always` | — | Chooses the minimum level of recorded messages. |
| `ui:menu.help.level_trace` | Trace | `cmd:diag.set_level { level: Trace }` | — | `always` | `ui:predicate.level_trace` | Records every message. |
| `ui:menu.help.level_debug` | Debug | `cmd:diag.set_level { level: Debug }` | — | `always` | `ui:predicate.level_debug` | Records debug messages and above. |
| `ui:menu.help.level_info` | Info | `cmd:diag.set_level { level: Info }` | — | `always` | `ui:predicate.level_info` | Records informational messages and above. |
| `ui:menu.help.level_warn` | Warning | `cmd:diag.set_level { level: Warn }` | — | `always` | `ui:predicate.level_warn` | Records warnings and errors. |
| `ui:menu.help.level_error` | Error | `cmd:diag.set_level { level: Error }` | — | `always` | `ui:predicate.level_error` | Records errors only. |
| `ui:menu.help.clear_log` | Clear log | `cmd:diag.clear` | — | `always` | — | Removes the stored log records. |
| `ui:menu.help.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.help.report_issue` | Report an issue | `cmd:ui.open_external { target: ReportIssue }` | — | `always` | — | Opens the issue tracker in the default browser. |
| `ui:menu.help.changelog` | Changelog | `cmd:ui.open_external { target: Changelog }` | — | `always` | — | Opens the release notes. |
| `ui:menu.help.licenses` | Third-party licenses | `cmd:ui.open_external { target: Licenses }` | — | `always` | — | Opens the bundled license texts. |
| `ui:menu.help.about` | About Eidovra… | `cmd:ui.modal_open { kind: About }` | — | `always` | — | Shows the version, build and licenses summary. |

**The items of the menu as definitions (WG-6729).** `menu.help.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.help.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.help
def menu.help.item :: app_state -> int -> ui.menu_item.
menu.help.item(State, I) :=
    ( I == 0 -> Entry(At(Name("documentation"), NoKey(), Auto(), 17001), view.label("Documentation"), "", true, false, help.tip(17001), help.text(17001))
    ; I == 1 -> Entry(At(Name("keyboard"), NoKey(), Auto(), 17002), view.label("Keyboard shortcuts"), "", true, false, help.tip(17002), help.text(17002))
    ; I == 2 -> Entry(At(Name("show-log"), NoKey(), Auto(), 17003), view.label("Show log"), "", true, false, help.tip(17003), help.text(17003))
    ; I == 3 -> Sub(Name("log-level"), view.label("Log level"), [ Entry(At(Name("level-trace"), NoKey(), Auto(), 17004), view.label("Trace"), "", true, menu.pred.level_trace(State), help.tip(17004), help.text(17004))
                         , Entry(At(Name("level-debug"), NoKey(), Auto(), 17005), view.label("Debug"), "", true, menu.pred.level_debug(State), help.tip(17005), help.text(17005))
                         , Entry(At(Name("level-info"), NoKey(), Auto(), 17006), view.label("Info"), "", true, menu.pred.level_info(State), help.tip(17006), help.text(17006))
                         , Entry(At(Name("level-warn"), NoKey(), Auto(), 17007), view.label("Warning"), "", true, menu.pred.level_warn(State), help.tip(17007), help.text(17007))
                         , Entry(At(Name("level-error"), NoKey(), Auto(), 17008), view.label("Error"), "", true, menu.pred.level_error(State), help.tip(17008), help.text(17008)) ], "", "")
    ; I == 4 -> Entry(At(Name("clear-log"), NoKey(), Auto(), 17009), view.label("Clear log"), "", true, false, help.tip(17009), help.text(17009))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("report-issue"), NoKey(), Auto(), 17010), view.label("Report an issue"), "", true, false, help.tip(17010), help.text(17010))
    ; I == 7 -> Entry(At(Name("changelog"), NoKey(), Auto(), 17011), view.label("Changelog"), "", true, false, help.tip(17011), help.text(17011))
    ; I == 8 -> Entry(At(Name("licenses"), NoKey(), Auto(), 17012), view.label("Third-party licenses"), "", true, false, help.tip(17012), help.text(17012))
    ; I == 9 -> Entry(At(Name("about"), NoKey(), Auto(), 17013), view.label("About Eidovra…"), "", true, false, help.tip(17013), help.text(17013))  ; Separator() ).

def menu.help.items :: app_state -> array(ui.menu_item).
menu.help.items(State) := array.tabulate(10, I, menu.help.item(State, I)).
```

## 5. Notes

- `ui:menu.window.focus_menu`, `next_region`, `previous_region` use the shell's focus command, whose full definition is in commands-queries.md.
- The rows `ui:menu.tools.brushes` and `ui:menu.help.show_log` open panels through `cmd:panel.open`, the panel command of commands-queries.md §3.
- The browser profile shows the same rows; the Help rows open external pages through `Effect::OpenExternal` with the URLs of
  `eidovra-ui-model`.

## 6. Agent revocation (human control)

### REQ-UI-141 — A human revokes a running agent's grants in one action

- **Statement:** The Tools menu and the agent access modal give a human one control that removes every explicit grant of a running
  agent session's actor (`ui:menu.tools.agent_revoke_all`, `cmd:permission.revoke_all`). The next call of that agent is refused, and
  the control needs no confirmation, because revoking grants discards no project data (security/permission-commands.md section 2).
- **Priority:** must

#### AC-UI-141.1 — One action revokes all grants

- **Criterion:** For 100 scripted sessions with an agent holding 1 to 8 grants, one activation of `ui:menu.tools.agent_revoke_all`
  issues one `cmd:permission.revoke_all` and leaves the actor with zero grants, with 0 exceptions; the menu row is enabled only when
  `ui:predicate.mcp_connected` holds.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_sessions(100, agent_grants(1, 8))].
do := [activate("ui:menu.tools.agent_revoke_all")].
expect := [permission_revoke_all_commands_per_activation == 1, actor_grants_after_activation == 0, row_enabled_only_when(ui_predicate_mcp_connected) == true, exceptions == 0].
```

#### AC-UI-141.3 — One grant is revoked from the menu and from the panel

- **Criterion:** For 100 scripted sessions with an agent holding 2 to 8 grants, activating `ui:menu.tools.agent_revoke` with one chosen grant, and separately the per-row Revoke of `ui:panel.agent_permissions` for the same grant, each issues exactly 1 `cmd:permission.revoke` with that actor, capability and scope, leaves the other grants in place, and makes the next call that needed the revoked grant fail with `err:permission.denied`, with 0 exceptions; both controls are enabled only for the user actor.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_sessions(100, agent_grants(2, 8))].
do := [activate("ui:menu.tools.agent_revoke", chosen_grant), activate_row_revoke("ui:panel.agent_permissions", same_grant)].
expect := [permission_revoke_commands_per_activation == 1, revoke_actor == agent, revoke_capability == chosen_capability, revoke_scope == chosen_scope, other_grants_kept == true, next_call_for_revoked_grant == Err("permission.denied"), both_controls_enabled_only_for_user_actor == true, exceptions == 0].
```

#### AC-UI-141.2 — The next agent call is refused

- **Criterion:** After the activation of AC-UI-141.1, the next call of that agent is refused with `err:permission.denied` in 100 of
  100 runs, and no state changes.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_after_revoke_all(runs(100))].
do := [agent_next_call()].
expect := [refused_with_permission_denied_in_runs == 100, refusal_code == Err("permission.denied"), state_changes == 0].
```

## 7. Picking an entry (WG-6739)

`menu.route(State, Id)` is the command that the host event `MenuPick(Id)` submits (`architecture/runtime.md` section 2.2): the table function of the `Action` cell of the row whose `Entry` has the id `Id` (`menu.<name>.item`), applied to the payload the cell states. It is given for the rows whose cell states every field of the payload as a literal or as `toggle`; `toggle` is the negation of the current value (`fullscreen` is `Off` when it is the same mode, else the mode). The row 1002 (`ui:menu.file.new_sprite`, `cmd:sprite.create (form)`) opens the form of its command (`ParameterForm`, WG-6781 R3); its submission is `app.step` (`architecture/runtime.md` section 2.2). The other rows (a `(form)`, `(file pick)` or `<active ...>` cell, which the specification leaves to the boundary, and the rows of `cmd:ui.focus_set`, `cmd:ui.open_external`, `cmd:panel.open`, `cmd:panel.close`, `cmd:viewport.*` and `cmd:tool.set_tiled_mode`) submit no command in this version; the reasons are rows 4 to 6 of `tools/eidovra-spec/ledger-WG-6739.md`.

```noema menu.route
def menu.route.fullscreen :: app_state -> fullscreen_mode -> fullscreen_mode.
menu.route.fullscreen(State, Mode) := ( fullscreen(ui(State)) == Mode -> Off() ; Mode ).

def menu.route :: app_state -> u32 -> option(result(pair(app_state, array(effect)), str)).
menu.route(State, Id) :=
    ( Id == 1001 -> Some(cmd:ui.modal_open(NewProject(), State))
    ; Id == 1002 -> Some(cmd:ui.modal_open(ParameterForm(CommandRef("sprite.create")), State))
    ; Id == 1016 -> Some(cmd:ui.modal_open(ExportProfiles(), State))
    ; Id == 1022 -> Some(cmd:app.quit(State))
    ; Id == 3022 -> Some(cmd:ui.fullscreen_set(menu.route.fullscreen(State, Canvas()), State))
    ; Id == 3023 -> Some(cmd:ui.fullscreen_set(menu.route.fullscreen(State, Window()), State))
    ; Id == 3024 -> Some(cmd:prefs.set(ShowStatusBar(\+ show_status_bar(prefs(ui(State)))), State))
    ; Id == 3025 -> Some(cmd:prefs.set(ShowToolStrip(\+ show_tool_strip(prefs(ui(State)))), State))
    ; Id == 3026 -> Some(cmd:tool.set_show(Extras(), \+ extras(show(tool(session(State)))), State))
    ; Id == 3027 -> Some(cmd:tool.set_show(LayerEdges(), \+ layer_edges(show(tool(session(State)))), State))
    ; Id == 3028 -> Some(cmd:tool.set_show(SelectionEdges(), \+ selection_edges(show(tool(session(State)))), State))
    ; Id == 3029 -> Some(cmd:tool.set_show(AutoGuides(), \+ auto_guides(show(tool(session(State)))), State))
    ; Id == 3030 -> Some(cmd:tool.set_show(BrushPreview(), \+ brush_preview(show(tool(session(State)))), State))
    ; Id == 3031 -> Some(cmd:tool.set_show(BrushPreviewInPreview(), \+ brush_preview_in_preview(show(tool(session(State)))), State))
    ; Id == 14044 -> Some(cmd:ui.modal_open(AgentAccess(), State))
    ; Id == 15079 -> Some(cmd:workspace.reset_layout(Active(), State))
    ; Id == 15080 -> Some(cmd:ui.modal_open(WorkspaceManager(), State))
    ; Id == 15081 -> Some(cmd:ui.palette_open("", State))
    ; Id == 16001 -> Some(cmd:ui.modal_open(Preferences(), State))
    ; Id == 16002 -> Some(cmd:ui.modal_open(KeymapEditor(), State))
    ; Id == 16003 -> Some(cmd:prefs.set(Theme(System()), State))
    ; Id == 16004 -> Some(cmd:prefs.set(Theme(Light()), State))
    ; Id == 16005 -> Some(cmd:prefs.set(Theme(Dark()), State))
    ; Id == 17002 -> Some(cmd:ui.modal_open(KeyboardShortcuts(), State))
    ; Id == 17013 -> Some(cmd:ui.modal_open(About(), State))
    ; None() ).
```

