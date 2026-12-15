# Menus: table rules, predicates and keymap profiles

Owner: UI. Requirements `REQ-UI-020` to `REQ-UI-027`. Decision: ADR-0985 (menus are static data validated against the
registry; states are predicates over `MenuContext`). Browser keys: ADR-0903. Default keys: ADR-0497.

The menu rows are in four files: [menus-file-edit-view-image-layer-select.md](menus-file-edit-view-image-layer-select.md),
[menus-sprite-generate-geometry-rig.md](menus-sprite-generate-geometry-rig.md),
[menus-animation-physics-scene.md](menus-animation-physics-scene.md),
[menus-tools-window-settings-help.md](menus-tools-window-settings-help.md).

## 1. Row format

Every menu item is one table row. Its first cell is the identifier `ui:menu.<menu>.<item>` (the menu and item names are lowercase,
`[a-z][a-z0-9_]*` segments). The columns are, in order:

| Column | Content |
|---|---|
| ID | `ui:menu.<menu>.<item>` |
| Label | the English label as shown; `…` marks a row that opens a modal or a form |
| Action | a canonical command `cmd:<ns>.<verb>` with its payload note, a `ui:` shell command, or `submenu` for a row that opens a submenu |
| Shortcut | native chord; browser alternative in parentheses when it differs |
| Enabled | a `ui:predicate.*` name (§2), or `always` |
| Checked | a `ui:predicate.*` name for a toggle, or `—` for a non-toggle |
| Description | one sentence for the menu hint and the palette |

Rules:

1. A row with an action names exactly one canonical command. A row whose action is `submenu` names no command and is the header of a
   submenu whose rows have the id prefix of the header. A submenu header is also identified `ui:menu.<menu>.<submenu>`.
2. A row with a generated submenu (Window › Panels, Window › Workspaces, Tools › Tool, Settings › Theme) lists its static rows here; the
   generated rows are created from the named registry query at run time and have ids `ui:menu.<menu>.<submenu>.<name>` where `<name>` is the
   registry name in `[a-z][a-z0-9_]*` form. The generation rule is in §6.
3. Labels are the English strings of the table; other languages come from language packs, which replace a label by the template of its key (`editor/pixel-editor/parity-gaps/extensions.md` §4.3, ADR-1243).
4. Top-level menu rows are the headers `ui:menu.file` through `ui:menu.help`; they open their menu and have no action.
5. Separators are rows whose ID is `ui:menu.<menu>.sep_<n>`; they are not activatable.
6. The Enabled and Checked cells name a predicate either by its identifier `ui:predicate.<name>` or by its short name `<name>`;
   both forms denote the same predicate of §2. `always` is the predicate `ui:predicate.always` of §2, a real row of the table with
   the expression `true`, not a shorthand. The palette evaluates the same predicates for the rows it lists (command-palette.md §3.2).
7. A payload written `toggle` is computed by the boundary from the current state: the target value is the negation of the current
   value (for example `grid` visible becomes its opposite), and the boundary submits the command with that value.

Commands named in rows are owned by their namespace owner (contracts §9.1). `ui:`-prefixed actions are defined in
[commands-queries.md](commands-queries.md). The palette lists the same rows (command-palette.md §4.1).

## 2. Predicate vocabulary

Each row's Enabled and Checked cells name one of the predicates below. A predicate is a boolean expression over `MenuContext`
(types.md §5); it is evaluated once per frame in `view_menus` (view-models.md §3). Predicates are table rows so that their names resolve.

| ID | Expression |
|---|---|
| `ui:predicate.always` | `true` |
| `ui:predicate.project_open` | `project_open` |
| `ui:predicate.project_dirty` | `project_dirty` |
| `ui:predicate.document_open` | `document_open` |
| `ui:predicate.document_dirty` | `document_open && document_dirty` |
| `ui:predicate.sprite_active` | `document_open && sprite_active` |
| `ui:predicate.layer_selected` | `sprite_active && layer_selected` |
| `ui:predicate.layer_editable` | `sprite_active && layer_selected && !layer_is_background` |
| `ui:predicate.layer_mergeable_down` | `sprite_active && layer_selected && layer_mergeable_down` |
| `ui:predicate.cel_selected` | `sprite_active && cel_selected` |
| `ui:predicate.frame_selected` | `sprite_active && frame_selected` |
| `ui:predicate.tag_selected` | `sprite_active && tag_selected` |
| `ui:predicate.closed_documents_available` | `closed_documents_available` |
| `ui:predicate.tiled_off` | `sprite_active && tiled_mode == Off` |
| `ui:predicate.tiled_both` | `sprite_active && tiled_mode == Both` |
| `ui:predicate.tiled_x` | `sprite_active && tiled_mode == XAxis` |
| `ui:predicate.tiled_y` | `sprite_active && tiled_mode == YAxis` |
| `ui:predicate.show_extras` | `document_open && show_options.extras` |
| `ui:predicate.show_layer_edges` | `document_open && show_options.layer_edges` |
| `ui:predicate.show_selection_edges` | `document_open && show_options.selection_edges` |
| `ui:predicate.show_auto_guides` | `document_open && show_options.auto_guides` |
| `ui:predicate.show_brush_preview` | `document_open && show_options.brush_preview` |
| `ui:predicate.show_brush_preview_in_preview` | `document_open && show_options.brush_preview_in_preview` |
| `ui:predicate.render_binding_focused` | `document_open && render_binding_focused` |
| `ui:predicate.transfer_source_available` | `sprite_active && transfer_source_available` |
| `ui:predicate.mask_active` | `sprite_active && mask_active` |
| `ui:predicate.clipboard_has_content` | `clipboard_has_content` |
| `ui:predicate.undo_available` | `undo_available` |
| `ui:predicate.redo_available` | `redo_available` |
| `ui:predicate.node_selected` | `scene_open \|\| node_selected` |
| `ui:predicate.asset_selected` | `asset_selected` |
| `ui:predicate.bone_selected` | `bone_selected` |
| `ui:predicate.generator_selected` | `generator_selected` |
| `ui:predicate.scene_open` | `scene_open` |
| `ui:predicate.clip_selected` | `clip_selected` |
| `ui:predicate.simulation_active` | `simulation_state != None` |
| `ui:predicate.simulation_idle` | `simulation_state == Idle \|\| simulation_state == Paused` |
| `ui:predicate.simulation_running` | `simulation_state == Running` |
| `ui:predicate.job_running` | `job_running` |
| `ui:predicate.grid_visible` | `grid_visible` |
| `ui:predicate.rulers_visible` | `rulers_visible` |
| `ui:predicate.guides_visible` | `guides_visible` |
| `ui:predicate.onion_enabled` | `onion_enabled` |
| `ui:predicate.canvas_fullscreen` | `fullscreen == Canvas` |
| `ui:predicate.window_fullscreen` | `fullscreen == Window` |
| `ui:predicate.theme_system` | `theme == System` |
| `ui:predicate.theme_light` | `theme == Light` |
| `ui:predicate.theme_dark` | `theme == Dark` |
| `ui:predicate.status_bar_shown` | `status_bar_shown` |
| `ui:predicate.tool_strip_shown` | `tool_strip_shown` |
| `ui:predicate.mcp_connected` | `is_mcp_session_connected` |
| `ui:predicate.level_trace` | `log_level == Trace` |
| `ui:predicate.level_debug` | `log_level == Debug` |
| `ui:predicate.level_info` | `log_level == Info` |
| `ui:predicate.level_warn` | `log_level == Warn` |
| `ui:predicate.level_error` | `log_level == Error` |
| `ui:predicate.panel_open` | `the row's panel is open in the active workspace` (generated rows only) |
| `ui:predicate.tool_active` | `active_tool == the row's tool` (generated rows only) |
| `ui:predicate.workspace_active` | `active workspace == the row's workspace` (generated rows only) |

`status_bar_shown` and `tool_strip_shown` are the `Preferences` values, copied into `MenuContext`. The three generated predicates take the row's
name as their operand and are defined only for generated rows.

**The predicates as definitions (WG-6729).** `menu.pred.<name>(State)` is the predicate `ui:predicate.<name>` over `State`. Where `MenuContext` (`view-models.md` section 3.2) names a field of `AppState` that a definition can read, the predicate is that expression: `project_open`, `document_open`, `canvas_fullscreen`, `window_fullscreen`, `mcp_connected`. For every other predicate the specification names its source in prose (a selection, a layer, the history stack, a preference, a simulation, the log level) and gives no function from the state, so the definition is `false` and the row it gates is shown disabled (ledger of WG-6729): `closed_documents_available`, `project_dirty`, `document_dirty`, `sprite_active`, `undo_available`, `redo_available`, `mask_active`, `clipboard_has_content`, `layer_editable`, `tiled_off`, `tiled_both`, `tiled_x`, `tiled_y`, `grid_visible`, `rulers_visible`, `guides_visible`, `onion_enabled`, `status_bar_shown`, `tool_strip_shown`, `layer_selected`, `layer_mergeable_down`, `cel_selected`, `frame_selected`, `tag_selected`, `transfer_source_available`, `generator_selected`, `node_selected`, `bone_selected`, `asset_selected`, `clip_selected`, `simulation_idle`, `simulation_running`, `simulation_active`, `scene_open`, `theme_system`, `theme_light`, `theme_dark`, `level_trace`, `level_debug`, `level_info`, `level_warn`, `level_error`.

```noema menu.predicates
def menu.pred.project_open :: app_state -> bool.
menu.pred.project_open(State) := set.size(open_projects(session(State))) > 0.

def menu.pred.closed_documents_available :: app_state -> bool.
menu.pred.closed_documents_available(State) := false.

def menu.pred.project_dirty :: app_state -> bool.
menu.pred.project_dirty(State) := false.

def menu.pred.document_dirty :: app_state -> bool.
menu.pred.document_dirty(State) := false.

def menu.pred.document_open :: app_state -> bool.
menu.pred.document_open(State) := case(active_document(session(State)), [ Some(_) => true, None() => false ]).

def menu.pred.sprite_active :: app_state -> bool.
menu.pred.sprite_active(State) := false.

def menu.pred.undo_available :: app_state -> bool.
menu.pred.undo_available(State) := false.

def menu.pred.redo_available :: app_state -> bool.
menu.pred.redo_available(State) := false.

def menu.pred.mask_active :: app_state -> bool.
menu.pred.mask_active(State) := false.

def menu.pred.clipboard_has_content :: app_state -> bool.
menu.pred.clipboard_has_content(State) := false.

def menu.pred.layer_editable :: app_state -> bool.
menu.pred.layer_editable(State) := false.

def menu.pred.tiled_off :: app_state -> bool.
menu.pred.tiled_off(State) := false.

def menu.pred.tiled_both :: app_state -> bool.
menu.pred.tiled_both(State) := false.

def menu.pred.tiled_x :: app_state -> bool.
menu.pred.tiled_x(State) := false.

def menu.pred.tiled_y :: app_state -> bool.
menu.pred.tiled_y(State) := false.

def menu.pred.show_extras :: app_state -> bool.
menu.pred.show_extras(State) := menu.pred.document_open(State) and extras(show(tool(session(State)))).

def menu.pred.show_layer_edges :: app_state -> bool.
menu.pred.show_layer_edges(State) := menu.pred.document_open(State) and layer_edges(show(tool(session(State)))).

def menu.pred.show_selection_edges :: app_state -> bool.
menu.pred.show_selection_edges(State) := menu.pred.document_open(State) and selection_edges(show(tool(session(State)))).

def menu.pred.show_auto_guides :: app_state -> bool.
menu.pred.show_auto_guides(State) := menu.pred.document_open(State) and auto_guides(show(tool(session(State)))).

def menu.pred.show_brush_preview :: app_state -> bool.
menu.pred.show_brush_preview(State) := menu.pred.document_open(State) and brush_preview(show(tool(session(State)))).

def menu.pred.show_brush_preview_in_preview :: app_state -> bool.
menu.pred.show_brush_preview_in_preview(State) := menu.pred.document_open(State) and brush_preview_in_preview(show(tool(session(State)))).

def menu.pred.grid_visible :: app_state -> bool.
menu.pred.grid_visible(State) := false.

def menu.pred.rulers_visible :: app_state -> bool.
menu.pred.rulers_visible(State) := false.

def menu.pred.guides_visible :: app_state -> bool.
menu.pred.guides_visible(State) := false.

def menu.pred.onion_enabled :: app_state -> bool.
menu.pred.onion_enabled(State) := false.

def menu.pred.canvas_fullscreen :: app_state -> bool.
menu.pred.canvas_fullscreen(State) := case(fullscreen(ui(State)), [ Canvas() => true, _ => false ]).

def menu.pred.window_fullscreen :: app_state -> bool.
menu.pred.window_fullscreen(State) := case(fullscreen(ui(State)), [ Window() => true, _ => false ]).

def menu.pred.status_bar_shown :: app_state -> bool.
menu.pred.status_bar_shown(State) := false.

def menu.pred.tool_strip_shown :: app_state -> bool.
menu.pred.tool_strip_shown(State) := false.

def menu.pred.layer_selected :: app_state -> bool.
menu.pred.layer_selected(State) := false.

def menu.pred.layer_mergeable_down :: app_state -> bool.
menu.pred.layer_mergeable_down(State) := false.

def menu.pred.cel_selected :: app_state -> bool.
menu.pred.cel_selected(State) := false.

def menu.pred.frame_selected :: app_state -> bool.
menu.pred.frame_selected(State) := false.

def menu.pred.tag_selected :: app_state -> bool.
menu.pred.tag_selected(State) := false.

def menu.pred.transfer_source_available :: app_state -> bool.
menu.pred.transfer_source_available(State) := false.

def menu.pred.generator_selected :: app_state -> bool.
menu.pred.generator_selected(State) := false.

def menu.pred.node_selected :: app_state -> bool.
menu.pred.node_selected(State) := false.

def menu.pred.bone_selected :: app_state -> bool.
menu.pred.bone_selected(State) := false.

def menu.pred.asset_selected :: app_state -> bool.
menu.pred.asset_selected(State) := false.

def menu.pred.clip_selected :: app_state -> bool.
menu.pred.clip_selected(State) := false.

def menu.pred.simulation_idle :: app_state -> bool.
menu.pred.simulation_idle(State) := false.

def menu.pred.simulation_running :: app_state -> bool.
menu.pred.simulation_running(State) := false.

def menu.pred.simulation_active :: app_state -> bool.
menu.pred.simulation_active(State) := false.

def menu.pred.scene_open :: app_state -> bool.
menu.pred.scene_open(State) := false.

def menu.pred.mcp_connected :: app_state -> bool.
menu.pred.mcp_connected(State) := map.size(agent_sessions(session(State))) > 0.

def menu.pred.theme_system :: app_state -> bool.
menu.pred.theme_system(State) := false.

def menu.pred.theme_light :: app_state -> bool.
menu.pred.theme_light(State) := false.

def menu.pred.theme_dark :: app_state -> bool.
menu.pred.theme_dark(State) := false.

def menu.pred.level_trace :: app_state -> bool.
menu.pred.level_trace(State) := false.

def menu.pred.level_debug :: app_state -> bool.
menu.pred.level_debug(State) := false.

def menu.pred.level_info :: app_state -> bool.
menu.pred.level_info(State) := false.

def menu.pred.level_warn :: app_state -> bool.
menu.pred.level_warn(State) := false.

def menu.pred.level_error :: app_state -> bool.
menu.pred.level_error(State) := false.
```

## 3. Disabled rows

A disabled row is drawn with the disabled token and cannot be activated by pointer or keyboard. Its tooltip is `Not available: <reason>`,
where `<reason>` is the predicate's name without the `ui:predicate.` prefix, given by the reason table in view-models.md §3.3 (`layer_editable` → `needs an editable layer`). A row disabled by its command's own error is not disabled in the menu; the error is shown
as a notification after activation (command-palette.md §6).

## 4. Keymap profiles

### 4.1 Profiles

`KeymapProfile::Native` is the ADR-0497 default keymap. `KeymapProfile::Browser` is the same keymap with every chord of
platforms/browser-host.md §9.1 replaced by its alternative, as ADR-0903 requires. The menu rows show the chord of the active profile; the
browser profile shows the native chord in parentheses where it is not bound.

### 4.2 Browser alternatives used by the rows

| Native chord | Browser alternative | Command |
|---|---|---|
| `Mod+N` | `Mod+Alt+N` | `cmd:sprite.create` (File › New sprite, ADR-1156) |
| `Mod+W` | `Mod+Alt+W` | `cmd:document.close` |
| `Mod+O` | `Mod+Alt+O` | `cmd:project.open` |
| `Mod+Q` | `Mod+Alt+Q` | `cmd:app.quit` (browser: the row's tooltip explains that the browser closes the tab) |
| `Mod+Tab` | `Mod+Alt+Right` | next document |
| `Mod+Shift+Tab` | `Mod+Alt+Left` | previous document |
| `Mod+Alt+1`…`Mod+Alt+9` | `Mod+Alt+Shift+1`…`Mod+Alt+Shift+9` | select document 1…9 (moved off `Mod+1`…`Mod+9`, which the viewport uses for zoom, ADR-0976) |
| `Mod+Shift+N`, `Mod+Shift+T`, `Mod+Shift+W`, `Mod+T`, `Mod+R` | not bound | — |
| `Mod+Alt+N` (New sprite from selection) | not bound (the browser profile gives `Mod+Alt+N` to `cmd:sprite.create`, so the chord has one command per profile; New project has no default chord, DEF-UI-R7-981) | `cmd:clipboard.new_sprite_from_selection` |

Every other default chord is identical in both profiles. `Mod+S` is kept in the browser with `preventDefault` (ADR-0903 table).

The table below is the complete browser profile for the reserved chords of platforms/browser-host.md §9.1. Each reserved chord is either
replaced by the alternative shown or is not bound. Nothing else changes between profiles.

| Reserved chord (§9.1) | Browser profile | Command or action |
|---|---|---|
| `Mod+N` | `Mod+Alt+N` | `cmd:sprite.create` (File › New sprite, ADR-1156) |
| `Mod+T` | not bound | — |
| `Mod+W` | `Mod+Alt+W` | `cmd:document.close` |
| `Mod+Shift+N` | not bound | — |
| `Mod+Shift+T` | not bound | — |
| `Mod+Shift+W` | not bound | — |
| `Mod+Q` | `Mod+Alt+Q` | `cmd:app.quit`; the tooltip explains that the browser closes the tab |
| `Mod+Tab` | `Mod+Alt+Right` | next document (`cmd:workspace.select_tab` on the document group, then `cmd:ui.focus_set`) |
| `Mod+Shift+Tab` | `Mod+Alt+Left` | previous document (same path, reversed) |
| `Mod+Alt+1` … `Mod+Alt+9` | `Mod+Alt+Shift+1` … `Mod+Alt+Shift+9` | select document 1 to 9 (same path; see the native row above) |
| `Mod+R`, `F5` | not bound | — |
| `Mod+P` | `Mod+Alt+P` (reserved for a print or export-preview command; not bound in version 1) | — |
| `Mod+O` | `Mod+Alt+O` | `cmd:project.open` |
| `Mod+F` | `Mod+Alt+F` (reserved for a find command; not bound in version 1) | — |
| `Mod+L`, `Mod+D`, `Mod+H`, `Mod+J` | not bound | — |
| `F11` | not bound | `ui:menu.view.window_fullscreen` has no chord in this profile |
| `F12` | not bound | — |
| `Mod+Shift+I`, `Mod+Shift+J`, `Mod+Shift+C` | not bound | — |

Version 1 has no print, find or export-preview command, so the two alternatives `Mod+Alt+P` and `Mod+Alt+F` are reserved and not bound. Binding either
requires a command, a menu row and an entry here (ADR-0903). TEST-UI-111 fails if either chord is bound without such a row.

### 4.3 Default chords of the shell

| Chord | Native action | Notes |
|---|---|---|
| `Mod+Shift+A` | palette | Eidovra default, not in the browser reserved list |
| `Mod+Shift+F` | canvas fullscreen | Eidovra default |
| `F11` | window fullscreen (native only) | Not bound in the browser profile (browser-host.md §9.1); the View menu row is the browser surface |
| `Escape` | in-application cancel | Never bound to a command while the document is fullscreen (ADR-0903; browser-host.md §9.3) |
| `F10` | menu bar focus | |
| `Shift+F10` | context menu | |
| `F6`, `Shift+F6` | region cycle | |

Chords not listed here and not in the menu rows are unbound.

### 4.4 Conflicts

A chord is either global or scoped. A global chord is in the keymap of the profile and maps to at most one command (INV-UI-009). A
scoped chord is written with its region in parentheses (`(timeline focus)`, `(scene focus)`); the focused region handles it at
step 6 of focus-and-keyboard.md §4 before the global keymap, so it shadows a global chord only inside that region, and it must be
unique within that region. Global `Mod+D` (deselect) and scene-focus `Mod+D` (duplicate object) are therefore both valid. A user binding (`cmd:prefs.keymap_bind`) that conflicts is refused with
`err:prefs.chord_conflict` unless the request says to replace the other binding, in which case the other binding is unbound. A chord in the
browser reserved list is refused in the browser profile with `err:prefs.chord_reserved`. The keymap table is limited to
`KEYMAP_MAX_BINDINGS = 1024` entries.

## 5. Menu validity

The menu table is data. Its validity is checked by the registry test of TEST-UI-111: every `cmd:` in an Action cell exists in the registry; every
predicate name exists in §2; every row identifier is unique; every submenu header has at least one row; and every command whose registry
`Surfaces` lists a `ui:menu.*` identifier appears in exactly one row (TEST-UI-112).

## 6. Generated submenus

| Submenu | Generated from | Row id | Action |
|---|---|---|---|
| Window › Panels | `qry:panel.list` (all registry panels) | `ui:menu.window.panels.<name>` | `cmd:panel.open` when closed, `cmd:panel.close` when open; checked = `panel_open` |
| Window › Workspaces | `qry:workspace.list` | `ui:menu.window.workspaces.<name>` | `cmd:workspace.activate`; checked = `workspace_active` |
| Tools › Tool | `qry:tool.list` (ASE) | `ui:menu.tools.tool.<name>` | `cmd:tool.select`; checked = `tool_active` |
| Settings › Theme | the `ThemeSetting` values | `ui:menu.settings.theme.<name>` | `cmd:prefs.set` with `Theme`; checked by `theme_*` |

Generated rows are appended in the order of their source query; the generated item names are the registry names. The static rows of the
submenu header appear before them.

**The generated rows as definitions (WG-6729).** The rows of Tools > Tool are one per `ToolId` in declaration order, checked by `tool_active` (`menu.tool_checked(State, K)`, `K` the position of the tool), the rows of Window > Workspaces one per workspace of `workspaces-presets.md` section 2, checked by `workspace_active` (`menu.workspace_checked`), and the rows of Window > Panels one per row of the registry (`panel-registry.md` section 1), checked by `panel_open`, which is `false` here (no definition of the open panels of a tree is stated). They are built in `menu.tools.item` and `menu.window.item`.

```noema menu.generated
def menu.tool_checked :: app_state -> int -> bool.
menu.tool_checked(State, K) :=
    ( K == case(active(tool(session(State))),
                 [ Pencil() => 0, Eraser() => 1, Spray() => 2, Line() => 3, Curve() => 4, Rectangle() => 5, FilledRectangle() => 6, Ellipse() => 7, FilledEllipse() => 8, Contour() => 9, Polygon() => 10, PaintBucket() => 11, Gradient() => 12, Blur() => 13, Jumble() => 14, Eyedropper() => 15, Hand() => 16, Zoom() => 17, Move() => 18, RectangularMarquee() => 19, Lasso() => 20, MagicWand() => 21, Slice() => 22, TileDraw() => 23, EllipticalMarquee() => 24, PolygonalLasso() => 25, Text() => 26, Brush() => 27, SelectByColor() => 28 ]) ).

def menu.workspace_checked :: app_state -> int -> bool.
menu.workspace_checked(State, K) :=
    ( K == 0 -> workspace(ui(State)) == WorkspaceId("ui:ws.pixel_edit")
    ; K == 1 -> workspace(ui(State)) == WorkspaceId("ui:ws.procedural_synthesis")
    ; K == 2 -> workspace(ui(State)) == WorkspaceId("ui:ws.asset_variations")
    ; K == 3 -> workspace(ui(State)) == WorkspaceId("ui:ws.geometry_editing")
    ; K == 4 -> workspace(ui(State)) == WorkspaceId("ui:ws.skeletal_rigging")
    ; K == 5 -> workspace(ui(State)) == WorkspaceId("ui:ws.animation")
    ; K == 6 -> workspace(ui(State)) == WorkspaceId("ui:ws.physics_experimentation")
    ; K == 7 -> workspace(ui(State)) == WorkspaceId("ui:ws.material_palette")
    ; K == 8 -> workspace(ui(State)) == WorkspaceId("ui:ws.scene_composition")
    ; K == 9 -> workspace(ui(State)) == WorkspaceId("ui:ws.art_direction")
    ; K == 10 -> workspace(ui(State)) == WorkspaceId("ui:ws.export_compilation")
    ; workspace(ui(State)) == WorkspaceId("ui:ws.mcp_activity") ).
```

## 7. Requirements

### REQ-UI-020 — Every menu row maps to one canonical command or shell action

- **Statement:** Each row with an action names exactly one canonical command or `ui:` shell action that exists in the registry, and submenu rows name none.
- **Priority:** must

#### AC-UI-020.1 — Registry resolution

- **Criterion:** For all rows of the four menu files, the command or shell action exists in the registry with 0 unresolved names, and each row names exactly one action, with 0 exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ui.menu_row, holds(ui.row_has_action(R)) => holds(ui.action_in_registry(R) and ui.action_count(R) == 1)).
evidence := exhaustive.
```

### REQ-UI-021 — Enabled state is a predicate over MenuContext

- **Statement:** A row's enabled state is the value of its named predicate on the current `MenuContext`, and nothing else.
- **Priority:** must

#### AC-UI-021.1 — Predicate evaluation

- **Criterion:** For 5000 random `MenuContext` values and every predicate of §2, the enabled state of each row equals the predicate's expression evaluated by a reference evaluator, with 0 differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, menu_context, all(R, menu_row, holds(ui.row_enabled(R, C) == menu.reference_enabled(R, C)))).
evidence := sampled(gen.MenuContext, 5000).
```

### REQ-UI-022 — Checked state is a predicate

- **Statement:** A toggle row is checked exactly when its checked predicate holds, and non-toggle rows show no check mark.
- **Priority:** must

#### AC-UI-022.1 — Check marks

- **Criterion:** For 5000 random `MenuContext` values, the check mark of every toggle row equals its checked predicate and no non-toggle row shows a check mark, with 0 exceptions.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, menu_context, all(R, menu_row, holds(ui.is_toggle(R)) => holds(ui.check_mark(R, C) == ui.checked_predicate_value(R, C))) & all(R, menu_row, holds(ui.is_toggle(R) == false) => holds(ui.check_mark(R, C) == false))).
evidence := sampled(gen.MenuContext, 5000).
```

### REQ-UI-023 — Shortcuts are unambiguous per profile

- **Statement:** Within each keymap profile, one chord maps to at most one command, and every row's shortcut is the profile's chord for its command.
- **Priority:** must

#### AC-UI-023.1 — No duplicate chords

- **Criterion:** For both profiles and every row with a shortcut, the chord is bound to that row's command and to no other command, with 0 conflicts.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, keymap_profile, all(R, menu_row, holds(ui.has_shortcut(R, F)) => holds(ui.chord_command(ui.row_shortcut(R, F), F) == ui.row_command(R) and ui.chord_command_count(ui.row_shortcut(R, F), F) == 1))).
evidence := exhaustive.
```

### REQ-UI-024 — Coverage of command surfaces

- **Statement:** Every command whose `Surfaces` names a `ui:menu.*` row appears in exactly one row of the menu table.
- **Priority:** must

#### AC-UI-024.1 — Surface coverage

- **Criterion:** For every command of the registry whose surface names a menu row, the row exists and names the command; 0 commands missing and 0 rows with no command in the registry's surface list.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, command_id, holds(ui.surface_names_menu_row(K)) => holds(ui.menu_row_names_command(K))) & all(R, menu_row, holds(ui.row_has_command(R)) => holds(ui.surface_lists_row(ui.row_command(R), R))).
evidence := [exhaustive, exhaustive].
```

### REQ-UI-025 — Browser profile replaces reserved chords

- **Statement:** The browser profile binds no chord of the browser reserved list, and binds each alternative of §4.2.
- **Priority:** must

#### AC-UI-025.1 — Reserved chords absent

- **Criterion:** For the browser profile, no reserved chord of platforms/browser-host.md §9.1 is bound, and every alternative of §4.2 is bound to its command, with 0 exceptions.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [keymap_profile(browser)].
reference := browser_reserved_chords(platforms_browser_host_section_9_1).
expect := [bound_reserved_chords == 0, every_alternative_bound_to_its_command == true, exceptions == 0].
```

#### AC-UI-025.2 — Keymap disjoint from the reserved list

- **Criterion:** For the browser profile, the set of chords bound by the shell keymap file (`KeymapProfile::Browser`, default bindings and their
  alternatives of §4.2) has an empty intersection with the reserved list of platforms/browser-host.md §9.1, with 0 intersecting chords, and every
  alternative of §4.2 is bound to exactly the command in its row.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.count(ui.bound_chords(keymap_profile_browser()), C => array.any(browser_reserved_chords(), X => X == C)) == 0) & all(A, browser_alternative, holds(ui.chord_bound_to(ui.alternative_chord(A), keymap_profile_browser()) == ui.alternative_command(A))).
evidence := [concrete, exhaustive].
```

### REQ-UI-026 — Generated submenus follow the registry

- **Statement:** Generated submenus list exactly the items their source query returns, in the query's order, with the ids of §6.
- **Priority:** must

#### AC-UI-026.1 — Generation

- **Criterion:** For 200 random registries and workspace, tool and panel sets, the generated rows equal the source lists in order, with 0 differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, generated_submenu_case, holds(ui.generated_rows(G) == ui.source_lists_in_order(G))).
evidence := sampled(gen.GeneratedSubmenuCase, 200).
```

### REQ-UI-027 — Disabled rows explain themselves

- **Statement:** A disabled row cannot be activated, and its tooltip gives the reason of §3.
- **Priority:** should

#### AC-UI-027.1 — Activation and reason

- **Criterion:** For every row and every disabled state reached in 300 scripted runs, activation issues no command and the tooltip contains the reason text of the reason table, with 0 exceptions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_runs(300), disabled_states_reached_for_every_row()].
do := [activate_each_disabled_row()].
expect := [commands_issued_on_activation == 0, tooltip_contains_reason_text == true, exceptions == 0].
```
