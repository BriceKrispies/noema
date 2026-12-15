# Frontend: panels and inspectors

This is the subsystem index for the panels (`spec/frontend/panels/`). It covers the 20 template sections of
`spec/README.md` in order. The shared model is `common.md`; each of the <!--n:variants:PanelKind-->114 panel kinds has its own file, listed in §5 and §7.
Interfaces, consumed identifiers and contract requests are in `_interfaces.md`. The governing brief is section 14
of `requirements/source-brief.md` ("Panels and inspectors").

## 1. Purpose

Specifies every panel and inspector of the native and browser application, so that an implementation agent can build a
panel from its file without deciding layout, data source, command mapping, selection behaviour, state text, keyboard
behaviour or acceptance tests. A panel is a view over the document, the session and the ui layer, with no domain state of
its own.

## 2. Scope

- The panels named in brief section 14 and the further rows of the panel registry, with the identifiers `ui:panel.*` listed in `_interfaces.md`.
- The panel-level contracts shared by them: data states, local state, command dispatch, selection synchronization,
  context menus, keyboard focus, error line format, virtualization and pixel metrics.
- The panel-internal widgets specific to one panel (node editor, timeline grid, curve canvas, tile picker, mask summary).
- The native and browser differences of panels.

Out of scope: the shell (menus, docking, workspaces, dialogs), the viewport, the design-system tokens, and the panels owned
by other areas (viewport panel elements, render bindings, lights). Those are in other UI documents.

## 3. Responsibilities

- Map every panel's user action to exactly one owner command or one local view action.
- Define the query each panel reads, and how each data state is shown.
- Define the selection each panel shows and changes, through `selection.items`.
- Define the keyboard, accessibility and context-menu behaviour of each panel.
- Define the panel requirements with acceptance criteria and their tests.

## 4. Explicit non-responsibilities

- Command semantics, validation and undo behaviour: owned by the command's namespace owner.
- Visual tokens (colours, font families, corner radii): design system (DS).
- Menus, shortcuts and workspaces: shell (UI).
- Pixel rendering in the viewport and canonical renders: REN.
- The history, branch and revision model: PER.

## 5. Dependencies

Listed in `_interfaces.md` under "Consumes" (C-1 to C-23) and "Contract requests" (CR-1 to CR-5). The panels depend on the
architecture contracts (`contracts.md` sections 2, 4, 5, 9), the state model (`state-model.md` section 2), and the owners'
commands and queries as they are defined in each owner's directory.

## 6. Data structures

Shared types are in `common.md` §1 to §3 (`PanelKind`, `PanelDataState`, `PanelLocalState`, `RowKey`, `ContextMenuEntry`,
`ListWindow`). Each panel file defines its view-model types in its own section 6 (for example `LayerRow` in
`layer-hierarchy.md`, `GraphNodeView` in `generator-graph.md`). Panels define no domain types.

## 7. Public interfaces

Panel identifiers are `ui:panel.<name>` (`PanelKind::id`). The per-panel file of each panel gives its controls, each mapped to
its command, and its context menu. Commands and queries are not defined here: panels issue owners' commands, and their
`Surfaces` fields are the owners' concern (ADR-0960).

| File | Panel | Identifier | REQ block |
|---|---|---|---|
| `common.md` | Shared model | — | REQ-UI-300 to 309, 455 to 459 |
| `asset-browser.md` | Asset browser | `ui:panel.asset_browser` | 310–314, 460 |
| `project-explorer.md` | Project explorer, new-sprite modal | `ui:panel.project_explorer`, `ui:menu.file.new_sprite` | 315–319 |
| `document-hierarchy.md` | Document hierarchy | `ui:panel.document_hierarchy` | 320–324 |
| `layer-hierarchy.md` | Layer hierarchy | `ui:panel.layer_hierarchy` | 325–329 |
| `scene-hierarchy.md` | Scene hierarchy | `ui:panel.scene_hierarchy` | 330–334 |
| `generator-graph.md` | Generator graph | `ui:panel.generator_graph` | 335–339 |
| `generation-parameters.md` | Generation parameters | `ui:panel.generation_params` | 340–344 |
| `properties-inspector.md` | Properties inspector | `ui:panel.properties` | 345–349 |
| `transform-inspector.md` | Transform inspector | `ui:panel.transform` | 350–354, 464 |
| `geometry-inspector.md` | Geometry inspector | `ui:panel.geometry` | 355–359 |
| `skeleton-hierarchy.md` | Skeleton hierarchy | `ui:panel.skeleton` | 360–364 |
| `joint-constraints.md` | Joint constraints | `ui:panel.joint_constraints` | 365–369 |
| `ik-targets.md` | IK targets | `ui:panel.ik_targets` | 370–374 |
| `physics-parameters.md` | Physics parameters | `ui:panel.physics_params` | 375–379 |
| `materials.md` | Materials | `ui:panel.materials` | 380–384 |
| `palettes.md` | Palettes | `ui:panel.palettes` | 385–389 |
| `brushes.md` | Brushes | `ui:panel.brushes` | 390–394 |
| `selection-properties.md` | Selection properties | `ui:panel.selection_properties` | 395–399 |
| `animation-timeline.md` | Animation timeline (sprite), configure dialog | `ui:panel.timeline`, `ui:control.timeline.configure` | 400–404 |
| `animation-curves.md` | Animation curves | `ui:panel.animation_curves` | 405–409 |
| `frame-cel-management.md` | Frame and cel management | `ui:panel.frames_cels` | 410–414 |
| `tilesets.md` | Tilesets | `ui:panel.tilesets` | 415–419 |
| `art-direction.md` | Art direction | `ui:panel.art_direction` | 420–424 |
| `export-settings.md` | Export settings | `ui:panel.export_settings` and the `ui:control` ids of that file | 425–429 |
| `revision-history.md` | Revision history | `ui:panel.revision_history` | 430–434 |
| `diagnostics.md` | Diagnostics | `ui:panel.log` | 435–439 |
| `performance-profiling.md` | Performance profiling, job list | `ui:panel.performance`, `ui:panel.jobs` | 440–444 |
| `mcp-operations.md` | MCP operations | `ui:panel.mcp_operations` | 445–449 |
| `agent-changes.md` | Agent-generated changes | `ui:panel.agent_changes` | 450–454 |

The panels added after the first thirty (34 files) (every other row of `application-shell/panel-registry.md` except the viewport) have
these files:

| File | Panel | Identifier | REQ block |
|---|---|---|---|
| `agent-sessions.md` | Agent sessions | `ui:panel.agent_sessions` | 800–801 |
| `agent-permissions.md` | Agent permissions | `ui:panel.agent_permissions` | 802–803 |
| `animation-layers.md` | Animation layers | `ui:panel.animation_layers` | 804–805 |
| `animation-states.md` | Animation states | `ui:panel.animation_states` | 806–807 |
| `art-metrics.md` | Art metrics | `ui:panel.art_metrics` | 808–809 |
| `biomes.md` | Biomes | `ui:panel.biomes` | 810–811 |
| `colour.md` | Colour | `ui:panel.color` | 812–813 |
| `diagnostics-capabilities.md` | Diagnostics (pen capability rows) | `ui:panel.diagnostics` | 814–815 |
| `document-overrides.md` | Document overrides | `ui:panel.document_overrides` | 816–817 |
| `force-fields.md` | Force fields | `ui:panel.force_fields` | 818–819 |
| `generator-source.md` | Generator source | `ui:panel.generator_source` | 820–821 |
| `lights.md` | Lights | `ui:panel.lights` | 822–823 |
| `palette-remap.md` | Palette remap | `ui:panel.palette_remap` | 824–825 |
| `palette-usage.md` | Palette usage | `ui:panel.palette_usage` | 826–827 |
| `patterns.md` | Patterns | `ui:panel.pattern` | 828–829 |
| `pattern-editor.md` | Pattern editor | `ui:panel.pattern_editor` | 830–831 |
| `physics-bodies.md` | Physics bodies | `ui:panel.physics_bodies` | 832–833 |
| `projection.md` | Projection | `ui:panel.projection` | 834–835 |
| `colour-ramps.md` | Colour ramps | `ui:panel.ramps` | 836–837 |
| `reference-scenes.md` | Reference scenes | `ui:panel.reference_scenes` | 838–839 |
| `scatter-rules.md` | Scatter rules | `ui:panel.scatter_rules` | 840–841 |
| `sim-controls.md` | Simulation controls | `ui:panel.sim_controls` | 842–843 |
| `sim-timeline.md` | Simulation timeline | `ui:panel.sim_timeline` | 844–845 |
| `skin-weights.md` | Skin weights | `ui:panel.skin_weights` | 846–847 |
| `surface-inspector.md` | Surface inspector | `ui:panel.surface_inspector` | 848–849 |
| `tool-options.md` | Tool options | `ui:panel.tool_options` | 850–851 |
| `variation-set.md` | Variation set | `ui:panel.variation_set` | 852–853 |
| `variations.md` | Variations | `ui:panel.variations` | 854–855 |
| `render-bindings.md` | Render bindings | `ui:panel.render_bindings` | 856–858 |
| `scene-settings.md` | Scene settings | `ui:panel.scene_settings` | 859–860 |
| `depth-layers.md` | Depth layers | `ui:panel.depth_layers` | 861–862 |
| `preview.md` | Preview (reads the `DocumentView` playback fields) | `ui:panel.preview` | 863–864 |
| `recovery.md` | Recover files | `ui:panel.recovery` (registry row) | 145 (shell), 874 |
| `terrain.md` | Terrain | `ui:panel.terrain` (registry row) | 146 (shell), 875–876 |

## 8. State transitions

A panel has no state machine of its own. Its data state (`PanelDataState`, `common.md` §2) is derived each frame from its
query: Loading until the query for the current epoch answers, then Ready, Empty or Error. Its local state changes only by
view actions. Each file gives the state texts.

## 9. Algorithms

- Virtualized window computation (`common.md` §9.2, `ListWindow`).
- Epoch-keyed query reuse (`common.md` §4.1).
- Numeric drag-scrub: local preview, one command on release (`common.md` §4.3, ADR-0962).
- Euler conversion for the transform inspector (`transform-inspector.md`), nearest-rank percentiles for the performance panel
  (`performance-profiling.md`), Bézier wires for the generator graph (`generator-graph.md`), tile-grid hit-testing for the
  timeline (`animation-timeline.md`, integer arithmetic on the metrics of ADR-0965).

## 10. Mathematical semantics

Exact integer metrics for the timeline and palette grids; `f64` for the transform (contracts §10). The Euler round trip is
bounded at 1e-12 componentwise (REQ-UI-351). Angles are radians internally and degrees in the display (contracts §7.1). Time
is `TimeUs` with half-even rounding to the snap grid (REQ-UI-406).

## 11. Invariants

- INV-UI-300 and INV-UI-301 (`common-requirements.md` §14): panels hold no domain state; the selected set is `selection.items`.
- Every write is one envelope, and every view change is none (REQ-UI-301, REQ-UI-307).

## 12. Error behaviour

- Panel-local codes `err:panel.*` (`common.md` §8) are shown in the panel's error line and never reach a command.
- Owner errors are shown by their `err:` code and message verbatim; the panel never hides or rewrites them.
- A refused precondition re-reads the target and shows the code.

## 13. Edge cases

Each file states its own edge cases in its States and Controls tables. Shared ones: a target removed while selected (the
owner prunes the selection; the panel shows nothing, `common.md` §5 rule 5); a 65 536-row list (`common.md` §9.3); a filter
longer than 256 bytes (`common.md` §3); a numeric draft that does not parse (`common.md` §4.3); a drag cancelled by Escape
(no envelope).

## 14. Resource constraints

Fixed pixel metrics (`common.md` §9.1), `FILTER_BYTES_MAX = 256`, `QUERY_PAGE_ROWS_MAX = 512`, `OVERSCAN_ROWS = 8`,
`LOADING_SHOW_DELAY_MS = 150`, `PANEL_INSTANCES_PER_KIND_MAX = 4`, 24 open panels per workspace, 3 notifications per panel,
`SELECTION_ITEMS_MAX = 4 096` (from the selection owner, `interactions/selection-commands.md` §1), `PERF_WINDOW_FRAMES = 3 600`, `SAMPLER_STALE_MS = 2 000`.

## 15. Platform considerations

Native and browser show identical layouts and commands (`common.md` §10, REQ-UI-457). Differences are confined to file
access (PLAT effects), the clipboard, the performance panel's frame-time source (labelled), and the browser's reserved chords
(ADR-0903). The pen never selects by hover (ADR-0905).

## 16. Platform considerations for a backend without timers or compute

Panels that show GPU data (the performance pass breakdown) say so when the backend lacks the timers (ADR-1641). No panel
feature is removed on such a backend.

## 17. Security considerations

The MCP panel never displays a bearer or pairing token, only its state (REQ-UI-447). Export destinations are chosen through
the platform dialog and never typed as raw paths in the browser (ADR-0904). Panels never write files directly (contracts §5).
Destructive commands show confirmations naming the target (`common.md` §6). Agent changes are accepted only by fast-forward
promotion (ADR-0966).

## 18. Interaction behaviour

Shared keyboard model (`common.md` §7), ARIA tree and listbox patterns (`common.md` §11), drag rules per panel (refusals send
no envelope), context-menu rules (`common.md` §6), and one-envelope-per-commit rules (`common.md` §4). Per-panel keyboard tables
are in each file.

## 19. Testing requirements

Every REQ block in the table of §7 has one `TEST-UI-NNN` per requirement (for example `TEST-UI-310`), with `Verifies` naming
its acceptance criteria. Method mix: `ui-interaction` for control behaviour, `golden-image` for layout and metrics,
`property` for enumerable rules, `unit` for pure functions, `integration` for history and selection effects,
`static-analysis` for the pure-projection and no-token rules, `perf-regression` for virtualization. Tests run on the stack
(coordinator), not per change (stacked testing rule).

## 20. Acceptance criteria

The acceptance criteria of this subsystem are the `AC-UI-NNN.k` headings in the files of this directory. Their count, by
file, is listed in the generated `traceability/requirements-index.md`. The subsystem is complete when every panel file
passes `python tools/specval.py --check --area UI` for its own identifiers and every consumed identifier in `_interfaces.md`
is resolved by its owner.

## References

- WAI-ARIA Authoring Practices, tree view pattern: https://www.w3.org/WAI/ARIA/apg/patterns/treeview/
- pixel editor timeline documentation: https://www.pixel-editor.org/docs/timeline/
- egui_dock 0.23.0 documentation: https://docs.rs/egui_dock/0.23.0/egui_dock/
- Decisions: ADR-0960 to ADR-0967 and ADR-0026 (`spec/decisions/`), ADR-0901 (docking), ADR-1640 (browser GPU) and ADR-0903 (browser keys),
  ADR-0904 (browser storage), ADR-0905 (pen), ADR-0964 and ADR-0965 (virtualization and timeline metrics).
