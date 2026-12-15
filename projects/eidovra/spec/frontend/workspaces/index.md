# Editing workspaces (UI-WS)

Area code `UI`, owner directory `frontend/workspaces/` (with `frontend/mockups/`). Identifier range 650 to 799 (`REQ-UI-650` through the last number in that range). Subsystem index; the fifteen workspace documents are linked in section 2 and the visual mockups in `../mockups/index.md`.

A **workspace** is a named, persistent arrangement of panels, toolbars and a viewport tuned for one task. Every workspace is a value of `type:WorkspaceTemplate`. Switching workspace changes only the `ui` layer (`contracts.md` §3); it never changes a document. Each workspace document defines one `ui:ws.<name>` identifier.

| Workspace | Identifier | Document |
|---|---|---|
| Pixel editing | `ui:ws.pixel_edit` | [pixel-edit.md](pixel-edit.md) |
| Procedural synthesis | `ui:ws.procedural_synthesis` | [procedural-synthesis.md](procedural-synthesis.md) |
| Asset variations | `ui:ws.asset_variations` | [asset-variations.md](asset-variations.md) |
| Geometry editing | `ui:ws.geometry_editing` | [geometry-editing.md](geometry-editing.md) |
| Skeletal rigging | `ui:ws.skeletal_rigging` | [skeletal-rigging.md](skeletal-rigging.md) |
| Animation | `ui:ws.animation` | [animation.md](animation.md) |
| Physics experimentation | `ui:ws.physics_experimentation` | [physics-experimentation.md](physics-experimentation.md) |
| Material and palette editing | `ui:ws.material_palette` | [material-palette.md](material-palette.md) |
| Scene composition | `ui:ws.scene_composition` | [scene-composition.md](scene-composition.md) |
| Art direction | `ui:ws.art_direction` | [art-direction.md](art-direction.md) |
| Export and compilation | `ui:ws.export_compilation` | [export-compilation.md](export-compilation.md) |
| MCP activity and inspection | `ui:ws.mcp_activity` | [mcp-activity.md](mcp-activity.md) |

Shared rules (layout notation, breakpoints, focus, keyboard, errors, presets) are defined here once; each workspace document states only what differs. Cross-area values and identifiers this area consumes are listed in [_interfaces.md](_interfaces.md). Error codes are in [errors.md](errors.md).

## 1. Purpose

Professional tools are organised around tasks: a pixel artist, a rigger and an agent reviewing changes need different panels in different places. This area fixes, for each of the twelve tasks in the brief (section 14 "Editing workspaces"), the exact default arrangement, toolbar, task tools, screen geometry at 1920×1080 and 1366×768, interaction states, keyboard and focus behaviour, responsive collapse, native and browser differences, and an end-to-end walkthrough that needs no unspecified behaviour. It also fixes the rules that make all workspaces behave alike: the layout notation, the breakpoints and collapse order, persistence of layouts and presets, and the error vocabulary.

## 2. Scope

In scope: the <!--n:defs:ui:ws.!ui:ws.user-->fifteen workspaces; the default `DockTree` of each; the tool-options bar and task tools of each; the screen geometry of each at the two reference resolutions and at the minimum window; the workspace-specific use of the shell's workspace and panel commands; the focus and keyboard rules that apply inside each workspace; the MCP activity workspace's read surface.

Out of scope: the content and internals of individual panels (`frontend/panels/`), the shell chrome and dock mechanics (`frontend/application-shell/`), component visual states (`frontend/components/`), tokens and colours (`frontend/design-system/`), the viewport (`frontend/viewport/`), and the domain behaviour of every command a workspace invokes (owned by the namespace owners in `contracts.md` §9.1).

## 3. Responsibilities

- Define the fifteen `ui:ws.*` workspaces as `WorkspaceTemplate` values (section 6). The default tree of each is the shell's `preset(id)` (`application-shell/workspaces-presets.md` section 2), the single authority under rulings-r1 R10.3. This area cites that tree and annotates it; it defines no second tree (decision D-1 in section 7).
- Cite the default `DockTree` of each workspace as `preset(id)` and annotate it with pixel rectangles at both reference sizes and at the minimum window, derived from the reference metric set of `application-shell/types.md` section 9.1a (sections 11 and 21).
- Map every workspace control's event to a shell command, a panel command, or a documented `ui`-layer change.
- Fix responsive collapse, minimum sizes and focus order for all workspaces (sections 10, 11, 18).

## 4. Explicit non-responsibilities

- Workspaces do not own commands in any namespace. The namespaces `workspace`, `panel`, `ui`, `viewport`, `selection` and `prefs` belong to the UI shell (`contracts.md` §9.1, UI). This area only invokes the shell's commands as listed in section 7.
- Workspaces do not define domain behaviour. A tool that changes pixels is `cmd:draw.*`, a tool that changes a skeleton is `cmd:bone.*`, and similar.
- Workspaces do not store colours, sizes or fonts. They refer to `ui:` tokens owned by the design system.
- Workspaces do not define presets as a second representation. A preset is a user workspace of the shell (`type:WorkspaceId` with a saved `DockTree`), see section 6.

## 5. Dependencies

- Consumes `type:DockTree`, `type:WorkspaceId`, `type:PanelId`, `type:WorkspaceLayout`, `type:Preferences`, `type:UiState` (UI shell, see `_interfaces.md`).
- Consumes the panel identifiers `ui:panel.*` that the shell's panel registry defines (`application-shell/panel-registry.md` section 1; a name that is not a row is mapped by its section 1.2, `_interfaces.md` section 1.1), and the viewport identifiers `ui:viewport.*` (viewport owner).
- Consumes command identifiers of every namespace the tools invoke (listed per workspace; owners in `contracts.md` §9.1).
- Consumes the shell and design-system metrics of section 15 (values owned by `frontend/design-system/` and `frontend/application-shell/`; the reference metric set is the `REF_` constants, `application-shell/types.md` section 9.1a).
- Consumes ADR-0901 (egui_dock behind `DockTree`), ADR-0984 (window chrome), ADR-0952 (two densities, 24-point pointer slots), ADR-0985 (menus as static data), ADR-0956 (gestures commit on release), ADR-0903 (browser-reserved chords), ADR-0805 (browser pairing), and the decisions of section 7 that this area records (ADR-0998, ADR-0994).

## 6. Data structures

Workspace identity and layout values are owned by the UI shell (`type:WorkspaceId`, `type:DockTree`, `type:WorkspaceLayout`). This area owns the static description of each workspace.

### type:WorkspaceTemplate

- **Owner:** UI

```rust
/// Static description of one workspace: a Noema definition whose emitted Rust is a constant (ADR-0015). Owner: UI (this area).
/// One value per workspace; there are exactly fifteen (REQ-UI-651).
pub struct WorkspaceTemplate {
    pub id: WorkspaceId,                 // ui:ws.<name>; the shell's type
    pub title: &'static str,             // English title shown in Window > Workspace
    pub default_layout: DockTree,        // = preset(id) of application-shell/workspaces-presets.md section 2 (R10.3); not defined here
    pub tool_options: &'static [&'static str],   // ui:toolbar item ids, in left-to-right order
    pub task_tools: &'static [ToolId],   // ASE tool ids in the left tool strip (empty when none)
    pub primary_panel: PanelId,          // receives focus when the workspace opens
    pub document_kind_hint: Option<DocumentKind>, // used only to pick a workspace for a new document
}
```

### Presets

A **preset** is a user workspace: a `WorkspaceId` of kind `User` with a saved `DockTree`, created by `cmd:workspace.save_preset` and removed by `cmd:workspace.delete_preset` (both owned by the shell, `application-shell/commands-queries.md` §2). This area defines no preset type. Presets are stored in `Preferences` (shell owner), never in `project` or `session`. A preset's id is `ui:ws.user.<template>.<slug>`, where `<template>` is the built-in workspace it derives from (ADR-0994). The built-in workspaces are constants (ADR-0973) and are restored with `cmd:workspace.reset_layout`; they are never saved over or deleted.

## 7. Public interfaces

The workspace area invokes the following identifiers. Each is defined by its owner; this area states only its use. Full payloads, results, errors and undo are in the owner's document.

| Identifier | Owner | Use in this area | Undo |
|---|---|---|---|
| `cmd:workspace.activate` | shell | Make a workspace current (apply its saved layout, or its default tree when none is saved) | none (ui layer) |
| `cmd:workspace.reset_layout` | shell | Replace the current workspace's layout with its default tree and delete its saved layout (REQ-UI-653) | none (ui layer) |
| `cmd:workspace.save_preset` | shell | Save the current layout as a user workspace (a preset) | none (ui layer) |
| `cmd:workspace.delete_preset` | shell | Delete a user workspace (a preset) | none (ui layer) |
| `cmd:workspace.dock_move` | shell | Move a tab or panel to a drop target. Float is a drop on the floating target; re-dock is a drop on an edge, strip or group centre (section 18) | none (ui layer) |
| `cmd:workspace.resize_split` | shell | Set a split size while dragging a splitter; committed once on release (ADR-0956) | none (ui layer) |
| `cmd:workspace.select_tab` | shell | Make a tab active in its group | none (ui layer) |
| `cmd:panel.open` / `cmd:panel.close` | shell | Open a panel from the Window menu or palette; close a tab (data is not deleted) | none (ui layer) |
| `cmd:panel.set_collapsed` | shell | Collapse or expand a tab group | none (ui layer) |
| `cmd:ui.focus_set` | shell | Move keyboard focus to a region (section 18) | none |
| `cmd:viewport.set_zoom` | viewport | Zoom the viewport of a workspace | none (ui layer) |
| `qry:workspace.list` | shell | Templates and user workspaces, for the Window menu | not applicable |
| `qry:workspace.get` | shell | The current workspace, its layout and its state (section 10) | not applicable |
| `qry:panel.list` | shell | Panel descriptors and open state | not applicable |
| `cmd:selection.set` | viewport and UI (`selection.*`) | Set the object selection of the caller's actor and document (session state, per `(actor, document)`) | none (session) |
| `qry:selection.get` | UI (`selection.*`) | Read the selection set that every panel of a workspace shows (R10.1) | not applicable |

Where selection lives (rulings-r1 R10.1): the selection set is session state held per `(actor, document)`. Workspaces never keep a selection of their own: panels read the set through `qry:selection.get`, and the primary item shown in inspectors, the hover and the marquee in progress are presentation in `UiState`.

Decision D-1 (command names, DEF-UI-R1-650): the shell's names in the table above are the only names. Workspace activation is `cmd:workspace.activate`, reset is `cmd:workspace.reset_layout`, saving a user workspace is `cmd:workspace.save_preset` and deleting one is `cmd:workspace.delete_preset`. Float and re-dock are drop targets of `cmd:workspace.dock_move`; the shell defines no separate panel float, dock or focus command. Focus is `cmd:ui.focus_set`; viewport zoom is `cmd:viewport.set_zoom`.

The **state** of a workspace (section 10) is derived, not stored: `Default` when no saved layout exists for the workspace, `Customised` when one exists and validates, `Invalid` when a saved layout failed validation at load. `qry:workspace.get` returns the derived state with the layout, as the `state` field of `WorkspaceLayout` (`application-shell/workspaces-presets.md` section 1, ADR-1178).

## 8. Functional transformations

- **Template to layout.** `layout(template) = template.default_layout`, a pure function. The same template always yields the same tree.
- **Current layout.** `current(ws) = saved(ws)` when a saved layout exists in `Preferences` and validates (section 9); otherwise `current(ws) = default_layout(ws)`.
- **Collapse.** `collapse(tree, W, H)` applies the rules of section 10 to the current tree and returns a derived tree for rendering. It never modifies the saved tree.
- **Rectangles.** `rect(tree, work_area)` evaluates section 11 for every leaf.

## 9. Algorithms

Layout validation (run on every saved tree before it is applied, and after every drag commit):

1. Every panel id in the tree is a registered panel identifier (`ui:panel.*`). An unregistered id is not a validation failure: it is removed from the tree, its tab group keeps its other tabs, a tab group left empty is removed, and `err:workspace.layout_panel_unknown` is posted as a `Warning` notification on load. Steps 2 to 5 then run on the repaired tree. This is the only behaviour for an unregistered id; no load fails and no tree is replaced because of it.
2. Every panel id appears at most once in the tree.
3. Tree depth is at most `DOCK_MAX_DEPTH` (24), a tab group holds at most `DOCK_MAX_TABS_PER_GROUP` (32) tabs, and the tree holds at most `DOCK_MAX_NODES` (256) nodes (`ShellLimits`, `application-shell/types.md`).
4. Every fixed size is an integer in `[120, 4096]` points; every split has exactly two children; at most one child of a split is `*`.
5. Any failure is reported as `err:workspace.layout_invalid` (shell, section 6 of `commands-queries.md`). A tree that fails validation at load is replaced by the default tree of its workspace, one diagnostic is recorded (`cmd:diag.record`), and the document is not changed.

## 10. State transitions

Workspace states (per window):

| State | Meaning | Entered by | Left by |
|---|---|---|---|
| `Default` | Default tree shown | activation without a saved layout; reset | any committed edit; activation of another workspace |
| `Customised` | Saved layout in effect | a committed drag, open, close or float | reset; activation of another workspace (layout is kept, not lost) |
| `Invalid` | Saved layout failed validation at load | load of a bad preference | immediate fallback to `Default` in the same frame |

The collapse state (`Collapsed`) is orthogonal to these states: it is a derived rendering that depends only on the window size and is never saved.

Activation of another workspace never discards the customised layout of the previous one: it is kept under its workspace id.

### Breakpoints and collapse order

Sizes are the **window** size in points (native: the inner size of the window; browser: the page viewport). Width `W` is `wide` (W ≥ 1600), `standard` (1280 ≤ W < 1600) or `compact` (1024 ≤ W < 1280). Height `H` is `tall` (H ≥ 900), `short` (720 ≤ H < 900) or `minimal` (640 ≤ H < 720). Work-area sizes are derived in section 11.

Each step below has its own condition. A step applies whenever its condition holds, in this order:

| Step | Condition | Effect |
|---|---|---|
| 1. Side docks narrow | `W` compact | Every side dock is 200 points wide (its minimum), regardless of its template width |
| 2. Secondary groups become rails | `W` compact | In each side dock, every tab group that is not the first group becomes a 24-point icon rail at the dock's outer edge, outside the 200-point dock width (the window edge for the left dock, the right edge for the right dock); the first group takes the full height of the dock. The rail's panel opens as an overlay of the dock width (section 18) |
| 3. Bottom docks shrink | `H` minimal, or the viewport would be below 320 points high with the bottom docks at their template heights | Every bottom dock of a fixed size (the group below the Document group in the centre column) is 120 points high (`BOTTOM_DOCK_MIN_H`); a fitted bottom dock (`SecondFit`, ADR-1648) is already its content's height and shrinks to 120 only when the viewport would otherwise be below 320 points |
| 4. Tool labels hide | `W` compact | The left tool strip (40 points) keeps its icons; the chord shows as a tooltip only |

Consequences, which every workspace document follows:

- `W` standard or wide and `H` short or tall: **no step applies**, except the floor rule of step 3 when it triggers. The arrangement is the default tree evaluated on the work area of that window size. 1366×768 is in this class: its arrangement is `preset(id)` allocated by `docking.md` section 5.2 on the 1326×688 work area, with no override (and with step 3 only where the floor rule fires).
- The **viewport** is the body of the Document group, that is the group rectangle minus its `tab_strip_h` (24-point) tab strip (`workspaces-presets.md` section 2.0). The floor rule of step 3 is evaluated on `preset(id)` at its template heights: if the viewport would be shorter than 320 points, step 3 applies even at a short or tall height. The animation workspace at 1366×768 is the only case (section 2 of `animation.md`).
- `H` minimal applies step 3 only. `W` compact applies steps 1, 2 and 4. At 1024×640 (both compact and minimal), steps 1 to 4 all apply.
- Rectangle derivation for a collapsed workspace: first the side docks take 200 points and any rail takes 24 points outside its dock, then the middle column takes the remaining width minus the splitters, then bottom docks take 120 points. Each workspace document shows the result as a table.
- A step never reduces the viewport below 480×320 points. If a side dock cannot fit beside the viewport at its minimum after step 1, that dock becomes an overlay instead of a split.
- No step moves a panel into a different dock side or reorders tabs.

## 11. Mathematical semantics

Split geometry is the allocation of `application-shell/docking.md` section 5.2, and this area adds no second rule. For a split of extent `L` (width for `H`, height for `V`), `sep = SPLITTER_W` (5) and `avail = L − sep`. With `FirstFixed(p)` the first child is `clamp(p, m1, avail − m2)` and the second is `avail − first`; with `SecondFixed(p)` the second child is `clamp(p, m2, avail − m1)` and the first is `avail − second`. `m1` and `m2` are the `min_extent` values of docking.md section 5.1 (a tab group is `SIDE_DOCK_MIN_W` (200) wide and `BOTTOM_DOCK_MIN_H` (120) high at least). All arithmetic is integer. The clamp matters in one place at the reference sizes: a left or right dock stacked as `V[a=600, b=*]` (pixel editing, left; procedural synthesis, right) has `avail = 683` at 1366×768, so the first group is `clamp(600, 120, 563) = 563` high and the second is 120 high, not 83.

The fixed sizes of the notation are exact points: `FirstFixed` and `SecondFixed` of `docking.md` section 1 (decision D-2, section 21; ADR-0998).

Work area (the reference metric set `REF_MENU_BAR_H` 24, `REF_CONTEXT_BAR_H` 32, `REF_STATUS_BAR_H` 24 and `REF_TAB_STRIP_H` 24 of `application-shell/types.md` section 9.1a, the single source): the window minus the left tool strip (`TOOL_STRIP_W` 40), the menu bar (`REF_MENU_BAR_H` 24), the tool-options bar (`REF_CONTEXT_BAR_H` 32) and the status bar (`REF_STATUS_BAR_H` 24), so the work area of a window `W × H` is `(W − 40) × (H − 80)` (`work_area_ref` of types.md section 9.1a) and its origin is `(40, 56)`:

| Window | Work area `x`, `y` ranges | Width × height |
|---|---|---|
| 1920×1080 | `x ∈ [40, 1920)`, `y ∈ [56, 1056)` | 1880 × 1000 |
| 1366×768 | `x ∈ [40, 1366)`, `y ∈ [56, 744)` | 1326 × 688 |
| 1024×640 (minimum) | `x ∈ [40, 1024)`, `y ∈ [56, 616)` | 984 × 560 |
Dock sizes are fixed points, so no tree changes with density. At any density other than the reference set the bars differ by at most 2, 4 and 2 points and the work area by at most 8 points of height (types.md section 9.1a); the tables of this area use the reference set only, as `AC-UI-050.4` of the shell does.
Dock sizes are fixed points, so no tree changes with density; at Standard density the bars are 26, 32 and 24 points and the work area is 8 points shorter (types.md section 9.1a).

**Common derivation of every rectangle table.** Every `preset(id)` has the form `H[a=A, b=*](Left, H[a=*, b=B](Centre, Right))`, where `Centre` is `V[a=*, b=b](DOC, Bottom)` and the Left and Right docks are one tab group or `V[a=N, b=*]` of two groups. With `W` the window width, `Hh` the work-area height (1000 or 688) and `L1` the first group of a stacked dock:

- Left dock: `x = 40`, `width = A`. Right dock: `x = W − B`, `width = B`. Centre: `x = A + 45`, `width = W − 50 − A − B` (that is `1870 − A − B` at 1920 and `1316 − A − B` at 1366).
- Centre column: the DOC group is `y = 56`, `height = Hh − 5 − b`; the Bottom group is `y = 56 + (Hh − 5 − b) + 5`, `height = b`. The viewport is the DOC group below its 24-point tab strip: `y + 24`, `height − 24`.
- A stacked dock: its first group is `y = 56`, `height = min(N, Hh − 5 − 120)`; its second group is `y = 56 + first + 5`, `height = Hh − 5 − first`.
- At 1024×640 the steps of section 10 replace these formulas. `RL` is 24 when the Left dock holds two groups and 0 otherwise, and `RR` likewise for the Right dock. The left rail is `x = 40`, `width = 24`; the Left dock is `x = 40 + RL`, `width = 200`; the Centre is `x = 245 + RL`, `width = 574 − RL − RR`; the Right dock is `x = 824 − RR`, `width = 200`; the right rail is `x = 1024 − RR`, `width = 24`. Rails and first groups are 560 high. The DOC group is 435 high (`560 − 120 − 5`), the viewport 411 high, and the Bottom group is `y = 496`, 120 high. The 480×320 floor holds in every case (the narrowest viewport is 526 × 411).

A rectangle spans from its `x` to `x + width` exclusive, and the 5-point splitter lies between two rectangles and belongs to neither. Every rectangle in every workspace document is an integer rectangle and is compared with tolerance 0 (section 20 and [criteria.md](criteria.md), AC-UI-651.2).

## 12. Invariants

### INV-UI-650 — Workspace switch is state-neutral for documents

- **Statement:** A workspace switch never modifies `project` or `session` state.
- **Verification:** replay

```test
kind := replay.
given := [replay_log(workspace_switches)].
expect := [project(state_after_replay) == project(state_without_switches), session(state_after_replay) == session(state_without_switches)].
```

### INV-UI-651 — Default trees are valid at every reference size

- **Statement:** The default tree of each template passes section 9 validation and yields non-negative rectangles at 1920×1080, 1366×768 and 1024×640.
- **Verification:** unit

```formal
statement := all(K, preset_id, holds(array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008"], I => ui.invariant(ui.preset(K), I))
        and array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => array.all(ui.layout_rects(ui.layout(ui.preset(K), width(S), height(S))), R => width(R) >= 0 and height(R) >= 0)))).
evidence := exhaustive.
```

### INV-UI-652 — Every named panel exists

- **Statement:** Every panel id named in the fifteen workspace documents is a row of the shell's panel registry (`application-shell/panel-registry.md` section 1). No exception applies.
- **Verification:** static-analysis

```formal
statement := all(P, ui.named_panel_id, holds(array.any(ui.panel_registry_ids(), X => X == P))).
evidence := static("panel ids named in the fifteen workspace documents against application-shell/panel-registry.md section 1").
```

## 13. Error behaviour

Errors are listed in [errors.md](errors.md). Workspace errors are values returned by the shell's commands and are shown **inline**: on the field, row or status item that caused them. No workspace error is shown in a modal dialog, and no workspace surface uses a modal dialog for a confirmation. Where a workspace needs a choice (for example, a refused skinned-rest change, a remap before removal, or an export overwrite decision) the choice appears inline in the panel or status bar of the workspace that raised it, with the exact surface named in that workspace document. An invalid saved layout falls back silently to the default tree and records one diagnostic.

## 14. Edge cases

- **Window below 1024×640 (native).** The native window cannot be sized below 1024×640 (winit minimum inner size). A resize request below that size produces a window of exactly 1024×640.
- **Window below 1024×640 (browser).** The page sets `min-width: 1024px; min-height: 640px`. The page scrolls horizontally and vertically under the canvas; the canvas keeps the 1024×640 layout; every panel stays interactive. The layout is never replaced by a message and no panel is locked. This rule replaces the message rule of the shell's `docking.md` §5.4, which is recorded as a contract issue in `_interfaces.md`.
- **A saved layout naming a panel id that is no longer registered (for example, a panel removed in a later build).** Section 9 step 1 applies: the id is removed from the tree, the tab group keeps its other tabs, a group left empty is removed, and `err:workspace.layout_panel_unknown` is posted as a warning. The same rule applies to a layout imported from a file.
- **Two windows of the same application (native only).** Each window keeps its own layout keyed by window and workspace id.
- **A panel floated out of the work area.** Clamped so that at least `FLOAT_VISIBLE_MIN_W` × `FLOAT_VISIBLE_MIN_H` of the panel (`application-shell/types.md` section 9) remains inside the work area when the window size changes (`docking.md` section 7.1).

## 15. Resource constraints

Shell metrics used by every workspace. Each value is read by name from the shell: a `ShellLimits` constant (`application-shell/types.md` section 9) or a `ShellMetrics` accessor (types.md section 9.1, which reads `ThemeTokens`). The rectangle tables of every workspace document use the values of this table; the names are the only source (decision D-3, `_interfaces.md` §3). The reference metric set of every table in this area is the `REF_` constants of `application-shell/types.md` section 9.1a; the Value column of the three bar rows states the reference value, and the running shell reads the active density through `ShellMetrics`.

| Metric | Value (points) | Source name |
|---|---|---|
| Menu bar height | 24 | `REF_MENU_BAR_H` (`ShellMetrics::menu_bar_h` at Compact) |
| Tool-options bar height | 32 | `REF_CONTEXT_BAR_H` (`ShellMetrics::context_bar_h` at Standard) |
| Status bar height | 24 | `REF_STATUS_BAR_H` (`ShellMetrics::status_bar_h` at Standard) |
| Left tool strip width | 40 | `TOOL_STRIP_W` |
| Tab strip height | 24 | `REF_TAB_STRIP_H` (`ShellMetrics::tab_strip_h`) |
| Icon rail width (collapsed secondary group) | 24 | `COLLAPSED_STRIP_W` |
| Side dock minimum width | 200 | `SIDE_DOCK_MIN_W` |
| Bottom dock minimum height | 120 | `BOTTOM_DOCK_MIN_H` |
| Viewport minimum | 480 × 320 | `VIEWPORT_MIN_W` × `VIEWPORT_MIN_H` |
| Splitter gap (occupied by the splitter) | 5 | `SPLITTER_W` |
| Splitter pointer hit width | 8 | `ShellMetrics::splitter_hit` |
| Splitter hit area (touch) | 24 | workspace rule of section 18 (pointer targets, ADR-0952) |
| Floating panel default size | 280 × 320 | `ShellMetrics::float_default_w` × `float_default_h` |
| Floating panel minimum size | 160 × 120 | `ShellMetrics::float_min_w` × `float_min_h` |
| Floating panel minimum visible part (section 14 clamp) | 48 × 24 | `FLOAT_VISIBLE_MIN_W` × `FLOAT_VISIBLE_MIN_H` |
| Dock edge drop band | 250 permille of the target extent, clamped to 24 to 96 | `DROP_EDGE_FRACTION_PERMILLE`, `DROP_EDGE_MIN`, `DROP_EDGE_MAX` |
| Dock depth / tabs per group / nodes per tree | 24 / 32 / 256 | `DOCK_MAX_DEPTH`, `DOCK_MAX_TABS_PER_GROUP`, `DOCK_MAX_NODES` |
| Floating panels per window | 16 | `DOCK_MAX_FLOATING` |

- User workspaces (presets): at most 32 in total and at most 8 per built-in workspace (`ShellLimits` `PRESETS_TOTAL_MAX` = 32 and `PRESETS_PER_WORKSPACE_MAX` = 8, ADR-0994).
- Workspace name (preset name): 1 to 40 Unicode scalar values after trimming (`PRESET_NAME_MAX_SCALARS` = 40, ADR-0994), no control characters, unique among all workspaces (case-sensitive). A name equal to a built-in workspace title is refused with `err:workspace.name_taken`.
- Floating panels: at most 16 per window (`DOCK_MAX_FLOATING`).
- Saved layout (preset record) in `Preferences`: at most 16384 bytes encoded (`PRESET_RECORD_MAX_BYTES`, ADR-0994).

## 16. Platform considerations

Native windows use the operating-system title bar and the in-window menu bar (ADR-0984). Browser workspaces fill the page with the same menu bar, toolbars and status bar. Presets and layouts are stored in `Preferences`: natively in the per-user preferences file, in the browser in OPFS under the preferences key. The layout file has no colour values, so it survives theme changes. Platform-specific workspace differences are listed in each workspace document under "Native and browser".

## 17. Security considerations

Layouts and presets contain only panel ids, numbers and names. A layout loaded from a file or a preference is validated (section 9) and cannot execute, open a URL or reach a command: a panel id is an enumerated value, not an expression. Agent-driven workspace changes (`cmd:workspace.*` through MCP) require the `write.workspace` capability (MCP ADR-0804) and never require `write.<document namespace>`.

## 18. Interaction behaviour

Shared rules that every workspace inherits:

- **Focus order.** `F6` moves focus to the next region, `Shift+F6` to the previous. Region order: menu bar, tool-options bar, left tool strip, viewport, then dock groups in tree order (left to right, top to bottom, the first tab group of each group first), then the status bar, then wrap to the menu bar. A region with nothing focusable, or that is not present in the workspace, is skipped (section 20, AC-UI-655.1).
- **Tabs.** `Ctrl+Tab` moves to the next tab of the focused tab group, `Ctrl+Shift+Tab` to the previous, wrapping (native profile). Arrow keys move between tabs when a tab strip has focus, in every profile; that is the only tab-group cycling of the `browser` profile. `Mod+Alt+Right` and `Mod+Alt+Left` are the browser alternatives of next and previous document (platforms/browser-host.md section 9.1), a different action, and no workspace binds them to tab groups.
- **Escape.** Closes the topmost overlay (popup, floating-panel overlay, rail overlay) and returns focus to the region it was opened from; with no overlay, focus returns to the viewport.
- **Activation of a rail.** Clicking an icon rail opens its panel as an overlay of the dock width; a second click on the same rail, or Escape, closes it.
- **Drag.** A tab is dragged by its label; a drop target is a dock edge (the band of section 15, `DROP_EDGE_FRACTION_PERMILLE` clamped to 24 to 96 points), a tab strip, or the centre of a group. Dropping on an edge splits; dropping on a strip inserts the tab; dropping on the centre of a group adds it as the last tab. The layout changes once, on release (ADR-0956).
- **Double-click** on a floating panel's title bar re-docks it into the group it was floated from, or into the group at the workspace's default position if that group no longer exists. This is one `cmd:workspace.dock_move`.
- **Panel close** removes the tab with `cmd:panel.close`. It does not delete panel data, and a closed panel is reopened with `cmd:panel.open` from the Window menu or the command palette.
- **Workspace commit rule for arrow nudges.** Arrow nudges of a selected object commit once per burst: a burst ends at the first non-arrow input, or when no arrow key has been pressed for 500 ms. Each arrow press is one transaction (contracts §4). It adds its step to `UiState.nudge_burst` (an `Option<(Timestamp, (i32, i32))>`: the deadline `due` and the accumulated steps in the workspace's own unit, a grid cell, 0.01 m, or one pixel) and sets the keyed timer `ui.nudge_burst` with `cmd:app.timer_set` and `due` = the press's `issued_at` + 500 ms. A later press replaces the timer and moves the deadline. Finalisation emits `Effect::Timer(TimerRequest::WakeAt)` when the armed wake changes, as in `procedural-synthesis.md` section 7.

**Tick subscriber `ui.nudge_burst`** (`architecture/state-model.md` section 2.4) reads and writes only `UiState.nudge_burst` and `UiState.nudge_due: Option<(i32, i32)>`. Its `on_tick(state, now')` returns the state unchanged with no effects when `nudge_burst` is `None` or its deadline is greater than `now'`. Otherwise it sets `nudge_due` to the accumulated steps, sets `nudge_burst` to `None`. It emits no effect: the `DomainEvent::TimerFired` for the key is already emitted by `cmd:app.tick` (`architecture/commands.md` section 5, step 3). The boundary observes a set `nudge_due` after any transaction or Tick and submits the workspace's commit command (section 8 of each workspace) with those steps as its own envelope; that envelope clears `nudge_due`. A non-arrow input ends a burst through the same path: its transaction moves `nudge_burst` to `nudge_due` and clears the keyed timer with `cmd:app.timer_clear`. The commit therefore lands on the first Tick at or after the deadline, or on the non-arrow input, and never on a Tick before the deadline. The same rule applies in geometry editing, scene composition and pixel editing (decision D-5, DEF-UI-R1-671).

**`ui.nudge_burst` as a definition (WG-6739).** The paragraph above restated: `ui.nudge_burst_on_tick(State, NowC)` is `Ok` of the pair of the state and no effects. The state is `State` unchanged when `UiState.nudge_burst` is `None()` or its deadline is greater than the clamped `NowC`; otherwise it is `State` with `nudge_due` set to `Some(steps)`, the accumulated steps of the burst (replacing any earlier `nudge_due`, as "sets" says), and `nudge_burst` set to `None()`. The setters are those of `application-shell/types.md` section 1.1. The subscriber returns no `Err`.

```noema ui.nudge_burst
def ui.nudge_burst_on_tick :: app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
ui.nudge_burst_on_tick(State, NowC, Requester) :=
    U is ui(State),
    case(nudge_burst(U),
         [ None() => Ok(( State, tick.no_effects ))
         , Some(B) => ( ui.ts(fst(B)) > ui.ts(NowC)
                        -> Ok(( State, tick.no_effects ))
                        ; Ok(( app_state.with_ui(State, ui_state.with_nudge_burst(ui_state.with_nudge_due(U, Some(snd(B))), None())), tick.no_effects )) ) ]).
```

Keyboard chords follow ADR-0497 and ADR-0903. The native chords below are the workspace actions whose default chord is reserved in the browser by `platforms/browser-host.md` section 9.1 (`F5`, `Mod+D`, `Mod+Tab`, `Mod+Shift+Tab`), plus `Shift+F5`, which that table does not list and which browsers use for a reload, so the `browser` profile binds it too (a PLAT deficiency asks for the row). The `browser` keymap profile binds none of the chords in the table; AC-UI-656.2 checks each row against this table and against section 9.1 (`F5` and `Mod+D` are "not bound" there; the `Mod+Tab` alternatives are different actions).

| Action (workspace document) | Native chord (ADR-0497) | Browser profile binding | Reach of the action in the browser |
|---|---|---|---|
| Evaluate generator instance (`procedural-synthesis.md` section 9) | `F5` | not bound | Evaluate button of the tool-options bar; `ui:menu.generate.evaluate` |
| Cancel running job (`procedural-synthesis.md` section 9) | `Shift+F5` | not bound | Cancel button of the tool-options bar (`cmd:job.cancel`) |
| Refresh audit and session queries (`mcp-activity.md` section 9) | `F5` | not bound | Automatic refresh on each audit append; Enter on the sessions list |
| Duplicate selected keys (`animation.md` section 9) | `Ctrl+D` | not bound | Alt-drag copy on the timeline (`animation.md` section 5) |
| Deselect pixel selection (`pixel-edit.md` section 8) | `Ctrl+D` | not bound | `ui:menu.select.none` |
| Next tab of the focused tab group (this section) | `Ctrl+Tab` | not bound | Arrow keys on a focused tab strip |
| Previous tab of the focused tab group (this section) | `Ctrl+Shift+Tab` | not bound | Arrow keys on a focused tab strip |

A user may bind any of these chords in preferences; the browser then applies the binding when the browser delivers the key (platforms/browser-host.md section 9.1).

### Job policy and accessibility

The **Job policy** (targets, commit while running, supersession, queue depth of `WS_JOBS_IN_FLIGHT_MAX` = 4, unchanged input, run control) and the **Accessibility** rules (names and roles, native tree, browser screen reader, focus visibility, contrast, reduced motion, pointer and touch) of every workspace are in [shared-rules.md](shared-rules.md). References to "index section 18" for a job or accessibility rule mean that file.

## 19. Testing requirements

The commands, transitions and view models that a workspace drives are emitted from Noema definitions (ADR-0015). Their behaviour is verified by agreement between the emitted Rust and Noema's reference machine, and by the acceptance criteria of their owners. The tests below cover what this area owns: the trusted runtime's rendering of the workspace view models, the layout rules and the interaction states. Canvas output shown in a workspace is the canonical output bit for bit (ADR-0016), so a canvas comparison is exact.

### TEST-UI-650 — Default trees at all three sizes

- **Verifies:** AC-UI-651.1, AC-UI-654.1
- **Method:** ui-interaction

### TEST-UI-651 — Golden screenshots of every workspace

- **Verifies:** AC-UI-651.2, AC-UI-657.1
- **Method:** golden-image
- **Golden files:** the stored image of workspace `W` at window size `Size` is `goldens/ui/workspace/<W>.<width>x<height>.png` of `crates/eidovra-conformance` (`verification/test-data.md` section 1.2); the three sizes are 1920x1080, 1366x768 and 1024x640.

### TEST-UI-652 — Layout round trip

- **Verifies:** AC-UI-652.1
- **Method:** property

### TEST-UI-653 — Focus order, Escape and collapse order

- **Verifies:** AC-UI-654.2, AC-UI-655.1, AC-UI-658.1
- **Method:** ui-interaction

### TEST-UI-654 — Browser below the minimum window

- **Verifies:** AC-UI-658.2
- **Method:** ui-interaction

## 20. Acceptance criteria

The acceptance criteria of REQ-UI-650 to REQ-UI-659 are in [criteria.md](criteria.md). Per-workspace criteria are in each workspace document.

## 21. Glossary of layout notation

The notation (`H[a=260, b=*]`, `V[a=*, b=240]`, `Tabs(active=i)[...]`, fixed sizes as `SplitSize::FirstFixed` and `SecondFixed`, the DOC group) is the one of `application-shell/workspaces-presets.md` section 2.0a and is explained in [shared-rules.md](shared-rules.md). It is documentation of the `DockTree` value, not a second representation.

## Standing requirement count

This area defines REQ-UI-650 to REQ-UI-659 in `criteria.md`, with their acceptance criteria, and the fifteen workspace documents define REQ-UI-660 to REQ-UI-779, one block of ten identifiers per workspace in the order of section 2. The mockups index defines REQ-UI-780 and REQ-UI-781. The remaining numbers of the area range are unused.

## Decisions recorded by this index

- **D-1 (commands and default trees):** the shell's names are used (section 7), and the single source of every default tree is `preset(id)` in `application-shell/workspaces-presets.md` section 2.0b (rulings-r1 R10.3). This area cites and annotates it and defines no second tree; on any difference the shell's tree governs.
- **D-2 (split representation):** fixed sizes are exact points (ADR-0998).
- **D-3 (shared metrics):** the values in section 15 are the shell's, read by name; the layout tables use the `REF_` reference metric set of `application-shell/types.md` section 9.1a.
- **D-4 (preset limits and errors):** user workspaces are limited by ADR-0994 (32 in total, 8 per built-in workspace, names of 40 scalar values, records of 16384 bytes); error codes are the shell's `err:workspace.*` codes.
- **D-5 (commit rule):** arrow nudges commit per burst with a 500 ms timer request (section 18).
- **D-6 (DOC group):** the DOC group is the tab group that holds `ui:panel.viewport`; every preset contains it, it is never closed, and the rectangle tables list it (strip included) and the viewport (its body) as separate rows (section 11).

The full text of D-1 to D-6 is in [shared-rules.md](shared-rules.md).

## References

- egui_dock 0.23.0 documentation, https://docs.rs/egui_dock/0.23.0/egui_dock/
- WCAG 2.2, 2.4.3 Focus Order, https://www.w3.org/TR/WCAG22/#focus-order
- WCAG 2.2, 2.5.8 Target Size (Minimum), https://www.w3.org/TR/WCAG22/#target-size-minimum
- MDN, Keyboard shortcuts reserved by browsers (background for ADR-0903), https://developer.mozilla.org/en-US/docs/Web/API/KeyboardEvent

### TEST-UI-684 — Workspace switch is state-neutral

- **Verifies:** INV-UI-650
- **Method:** replay

### TEST-UI-685 — Default trees valid at every reference size

- **Verifies:** INV-UI-651
- **Method:** unit

### TEST-UI-686 — Every named panel is a registry row

- **Verifies:** INV-UI-652
- **Method:** static-analysis
