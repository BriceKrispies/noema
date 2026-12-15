# Application shell

Owner: UI. Area code `UI`, identifiers `the UI shell range REQ-UI-010 to REQ-UI-149`. Architecture of the frontend:
[../index.md](../index.md). Decisions: ADR-0956 (as amended by ADR-0146 item 2), ADR-0957, ADR-0971 to ADR-0973, ADR-0983 to ADR-0985, ADR-0990 to ADR-0994, ADR-0146 and ADR-0998.

The shell is the frame in which every panel, document, toolbar, menu, dialog and notification lives. It
owns the native window and browser workspace equivalence, the title bar, the main menu bar, context
toolbars, the dock tree and its operations, tabbed documents, fullscreen editing modes, the status bar, the
command palette, modal dialogs, non-blocking notifications, job progress presentation, workspace presets
and their persistence, context menus, and the keyboard focus model. It does not own the contents of panels,
the viewport, the design tokens, or the domain commands that menus issue.

Document map:

| File | Contents |
|---|---|
| [window-and-chrome.md](window-and-chrome.md) | Native window, browser workspace, title bar, menu bar placement, toolbars, status bar placement, context menus |
| [types.md](types.md) | Owned Rust types: `UiState`, `Preferences`, `Notification`, `ModalState`, `Chord`, `KeyCode`, `MenuContext` |
| [types-constants.md](types-constants.md) | Section 9 of the types: `ShellLimits`, the metrics read from the design tokens, the reference metrics, the window minimum |
| [docking.md](docking.md) | `DockTree`, its operations, drop targets, split ratios, minimum sizes, tab groups, floating panels, collapse, close and restore, focus on activation, the drag state machine |
| [docking-layout.md](docking-layout.md) | The boundary clamp of every splitter (§5.2a), the layout function and viewport floor (§5.5) and the icon rails and rail overlay (§10b), a continuation of docking.md |
| [docking-requirements.md](docking-requirements.md) | Requirements `REQ-UI-030` to `REQ-UI-039` and their acceptance criteria for docking.md |
| [documents-and-fullscreen.md](documents-and-fullscreen.md) | Tabbed documents, document tab reconciliation, dirty-close flow, fullscreen modes |
| [workspaces-presets.md](workspaces-presets.md) | The fifteen built-in presets, user workspaces, persistence, migration, import and export |
| [arch-workspace-system.md](arch-workspace-system.md) | Workspace catalog of the expansion, the drawing workspace budget, inspector, progress, diagnostics, search and platform conventions (REQ-UI-2200 to 911) |
| [command-palette.md](command-palette.md) | Palette state machine, the search algorithm and ranking, display, execution |
| [dialogs-notifications-progress.md](dialogs-notifications-progress.md) | Modal stack, notifications and toasts, job progress presentation |
| [focus-and-keyboard.md](focus-and-keyboard.md) | Focus regions, focus transitions, keyboard navigation between regions, Escape order, text-field capture |
| [menus-predicates.md](menus-predicates.md) | Menu table rules, the `ui:predicate.*` vocabulary, browser shortcut alternatives, keymap profiles |
| [menus-file-edit-view-image-layer-select.md](menus-file-edit-view-image-layer-select.md) | Menu items: File, Edit, View, Image, Layer, Select |
| [menus-sprite-generate-geometry-rig.md](menus-sprite-generate-geometry-rig.md) | Menu items: Sprite, Generate, Geometry, 3D, Rig |
| [menus-animation-physics-scene.md](menus-animation-physics-scene.md) | Menu items: Animation, Physics, Scene |
| [menus-tools-window-settings-help.md](menus-tools-window-settings-help.md) | Menu items: Tools, Window, Settings, Help |
| [panel-registry.md](panel-registry.md) | Every `ui:panel.*` identifier, the status bar and toolbar identifiers, the context menu identifiers |
| [view-models.md](view-models.md) | Pure view-model functions, `MenuContext` derivation, the event-to-command rule for the shell |
| [commands-queries.md](commands-queries.md) | Every `cmd:ui.*`, `cmd:workspace.*`, `cmd:panel.*`, `cmd:prefs.*` command and `qry:` query |
| [commands-errors.md](commands-errors.md) | The error codes of the shell and the command summary (sections 6 and 7 of commands-queries.md) |
| [testing.md](testing.md) | Test identifiers, verification methods, golden-image set, acceptance summary |
| [testing-coverage.md](testing-coverage.md) | TEST-UI-139 to TEST-UI-168: the tests of the acceptance criteria that testing.md does not name |
| [panel-registry-edit-controls.md](panel-registry-edit-controls.md) | The `ui:control.*` identifiers of the commands of `editor/non-destructive/` (REQ-UI-148, TEST-UI-169) |
| [_interfaces.md](_interfaces.md) | What the shell needs from other areas and what it provides |

## 1. Purpose

Give every editing task one predictable frame: where menus, panels, documents, progress and messages appear,
and how the user moves keyboard focus and arranges panels, without any of that being domain logic.

## 2. Scope

In scope: everything listed in the introduction, on native (six targets, ADR-0906) and in the browser (ADR-0907).
Out of scope: panel contents, viewport behaviour, design tokens, domain command semantics, the palette's
execution of commands whose own specification defines their errors.

## 3. Responsibilities

- Own the layout model (`DockTree`), its persistence (`Preferences`) and its operations.
- Own the menu table, its predicates, and the mapping from each menu item to one canonical command.
- Own the palette search and its ranking, and the view functions. The palette search, `derive_menu_context` and the other pure functions that answer `qry:ui.*` live in the module `ui_queries` of `eidovra-core` (ADR-0022), so the core `query` and MCP reach them; every `view_*` function lives in `eidovra-view` only and calls them; `eidovra-ui-model` holds `UiState` and its plain-data types (`DockTree`, `WorkspaceLayout`, `ViewportState`, `Preferences`, `Notification`) and the presentation of the selection (`selection_primary`, hover and the marquee; the selection set itself is `SessionState` data of `eidovra-core`, rulings-r1 R10.1, built from the `SelectionTarget` and `SelectionScope` types that `eidovra-ui-model` defines, ADR-0022), and no function of `AppState`; `eidovra-ui` is the only caller of the view functions (crate-graph §2.1, rulings-r1 R1.2).
- Own modal, notification and progress presentation state.
- Own the focus region model and the keyboard routing between regions.
- Own the `cmd:ui.*`, `cmd:workspace.*`, `cmd:panel.*`, `cmd:prefs.*` namespaces and their queries.

## 4. Explicit non-responsibilities

- Domain commands (`cmd:layer.create`, `cmd:mask.select_all`, `cmd:history.undo`, ...) are defined by their
  owners. The shell names them in menu rows and palette entries and never redefines them.
- Panel contents, the viewport, and widget internals are owned by their directories.
- Design tokens and theme values are owned by DS. The shell names `ThemeSetting` only.
- The shell does not run jobs, read files, touch the GPU or the OS. It issues effects through commands only.
- Project persistence (open, save) belongs to PER. The shell's File menu issues PER's commands.

## 5. Dependencies

| Area | What the shell uses |
|---|---|
| ARCH | `Command`, `CommandEnvelope`, `CommandError`, `Effect`, `Tick`, `qry:app.status`, `qry:job.list`, `cmd:job.cancel`, `cmd:diag.*` |
| PER | `cmd:project.*`, `cmd:document.*`, `cmd:history.*`, `Revision` and `RevisionId` for dirty state |
| DATA | `Id<Document>`, `Id<Asset>`, `Id<Node>` in selection context, `ContentHash` |
| PXL, SYN, GEO, RIG, ANI, PHY, ENV, ART, RAS, EXP, EDIT, REN | The menu commands they own (see `_interfaces.md`) |
| VIEWPORT (UI) | `type:ViewportState`, `cmd:viewport.*` used by View menu items |
| DS | `ThemeTokens`, dimensions used by the chrome tables |
| PLAT | `type:FilePickRequest`, `type:ExternalTarget`, fullscreen and title handling by the host adapter |
| MCP, AUTO | Generated tool and CLI surfaces for every shell command |
| SEC | Capability gating of `ui.*` commands for agent sessions |

## 6. Data structures

Defined in [types.md](types.md) and [docking.md](docking.md). The shell's state is `UiState`, the `ui` layer of
`AppState` (contracts §3). The layer holds `DockTree` per workspace, the active workspace, the palette open
flag, the modal stack, notifications, fullscreen mode, the focus region and the panel UI states.

## 7. Public interfaces

Commands are in [commands-queries.md](commands-queries.md). Queries are `qry:ui.*`, `qry:workspace.*`,
`qry:panel.*`, `qry:prefs.*`. Every command is exposed to MCP and the CLI through ADR-0010 and ADR-0806.

## 8. Functional transformations

Each view is a pure function of `AppState` and `now` (view-models.md §2). Each command is a pure transition
owned by the shell: `transition(state, cmd) -> Result<(state, effects), err>`, with the algorithms given in
the focused documents.

## 9. Algorithms

- Dock drop, split, collapse and reconcile: docking.md §4 to §7.
- Palette matching and ranking: command-palette.md §2 to §4.
- Notification visibility and stacking: dialogs-notifications-progress.md §2 to §3.
- Focus transitions: focus-and-keyboard.md §3.
- Menu state evaluation: view-models.md §3.

## 10. State transitions

State diagrams: docking drag (docking.md §8), document close (documents-and-fullscreen.md §3), palette
(command-palette.md §1), modal stack (dialogs-notifications-progress.md §1), focus (focus-and-keyboard.md §1),
fullscreen (documents-and-fullscreen.md §4).

## 11. Mathematical semantics

Split geometry: a split node of axis `a` with ratio `r` (permille `p`, `r = p / 1000`) and extent `L` gives the children
`avail = max(0, L - SPLITTER_W)` (the splitter occupies `SPLITTER_W` = 5 points, ADR-0992), `first = floor(avail * p / 1000)` logical points and
`second = avail - first`, clamped by minimum sizes (docking.md §5.2). The hit zone of the splitter is `ShellMetrics::splitter_hit` = 8 points, centred on that gap. Fuzzy score arithmetic is integer (command-palette.md §2). No floating-point
value is persisted except as permille integers.

## 12. Invariants

Defined in [testing.md](testing.md) §1: `INV-UI-001` (node ids are unique), `INV-UI-002` (a tab reference lives in one group), `INV-UI-003` (exactly one focus owner while a region is visible), `INV-UI-004` (every menu row names an existing command), `INV-UI-005` (view models are pure), `INV-UI-006` to `INV-UI-008` (split ratio, non-empty groups, tree limits), `INV-UI-009` (chords are unique per region and profile). See [testing.md](testing.md).

## 13. Error behaviour

Every command lists its `err:` codes in its definition. A command that fails leaves `UiState` unchanged. A
layout that fails to load falls back to the built-in preset and posts a warning notification (workspaces-presets.md §5).

## 14. Edge cases

Window smaller than `MIN_WORKSPACE_W` by `MIN_WORKSPACE_H` (docking.md §5.4). A dock tree with more than
`DOCK_MAX_NODES` nodes is refused. A notification with an empty message is refused. A palette query longer
than `PALETTE_QUERY_MAX` characters is truncated at the boundary and reported. A document closed while its tab
is focused moves focus to the next region (documents-and-fullscreen.md §3.3).

## 15. Resource constraints

| Resource | Limit |
|---|---|
| Dock nodes per workspace | `DOCK_MAX_NODES = 256` |
| Dock depth | `DOCK_MAX_DEPTH = 24` |
| Floating windows per workspace | `DOCK_MAX_FLOATING = 16` |
| Side dock minimum width and collapse step | `SIDE_DOCK_MIN_W = 200`, `SIDE_DOCK_STEP_W = 40` (ADR-0992) |
| Bottom dock minimum height | `BOTTOM_DOCK_MIN_H = 120` (ADR-0992) |
| Viewport floor | `VIEWPORT_MIN_W = 480`, `VIEWPORT_MIN_H = 320` (ADR-0992) |
| Modal stack depth | `MODAL_MAX_STACK = 4` |
| Visible notifications | `TOAST_MAX_VISIBLE = 4`; retained `NOTIFICATION_MAX = 64` |
| Palette results kept | `PALETTE_RESULTS_MAX = 200` |
| Recent entries | `RECENT_MAX = 16` |
| User presets | `PRESETS_PER_WORKSPACE_MAX = 8`, `PRESETS_TOTAL_MAX = 32` (ADR-0994) |
| Preset name | `PRESET_NAME_MAX_SCALARS = 40` |
| Preset record size | `PRESET_RECORD_MAX_BYTES = 16384` (ADR-0994) |

All constants are in [types-constants.md](types-constants.md) (§9 of the types); their values come from ADR-0992 (collapse geometry) and ADR-0994 (preset limits).

## 16. Platform considerations

Native: operating-system window decorations, eframe window, file dialogs by PLAT, fullscreen by the window. Browser:
canvas fills the page, Fullscreen API from a user gesture, OPFS for preferences, reserved chords replaced
(ADR-0903). Both: the same menus, palette, dialogs, notifications and layouts. Platform differences are listed per
document in a "Platform" line.

## 17. Security considerations

UI commands do not grant capabilities. Agent sessions may issue `ui.*` and `workspace.*` commands under the
`write.ui` capability (SEC to confirm). Preferences never contain secrets. A layout or keymap import is parsed
strictly and size-limited before any state change. The browser never receives file-system paths from the core
(ADR-0904).

## 18. Interaction behaviour

Specified per control in the focused documents, and for the event classes in [view-models.md](view-models.md) §4.

## 19. Testing requirements

In [testing.md](testing.md). Summary: pure-function property tests, registry coverage tests for menus and palette,
replay tests for gestures, interaction tests through `ui-interaction`, and golden images of the chrome at three
window sizes in native and browser builds.

## 20. Acceptance criteria

Each requirement in this subsystem has acceptance criteria in its file. The subsystem is accepted when every
`REQ-UI-` in the requirements index has passing tests named in [testing.md](testing.md).
